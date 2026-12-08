#!/usr/bin/env python3
"""
Kooro Hard Gate & Real-Time Agent Hook Enforcer (Gate G-17).

Turns user product/UIUX feedback and historical regressions into hard blocking gates:
- Antigravity hooks (`--agy-hook`): SessionStart, PreToolUse, PostToolUse, Stop
- Claude Code hooks (`--claude-hook`): PreToolUse, Stop
- Git hooks (`--git-pre-commit`)
- CLI / CI audits (`--audit-workspace`, `--check-file <path>`, `--self-test`)
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any


SCRIPT_REPO_ROOT = Path(__file__).resolve().parent.parent
STAMP_FILE = Path("/tmp/kooro-proto-verified.stamp")

EXEMPT_PATH_PARTS = {
    "Tests",
    ".git",
    ".build",
    "dist",
    ".acky-worktrees",
    "node_modules",
    "archive-pre-g16",
    "brand-bakeoff",
}

FLOATING_GLASS_VIEW_FILES = {
    "Sources/Capi/Views/RootLauncherView.swift",
    "Sources/Capi/Views/CapiPanelRootView.swift",
    "Sources/Capi/Views/ClipboardHistoryView.swift",
    "Sources/Capi/Views/ActionsPopoverView.swift",
    "Sources/Capi/Views/ExpandingComposerField.swift",
    "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
    "Sources/Capi/Views/Notification/CapiNotificationBanner.swift",
}

KEYBOARD_SURFACE_FILES = {
    "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift",
    "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift",
    "Sources/Capi/Views/ExpandingComposerField.swift",
    "Sources/Capi/Views/RootLauncherView.swift",
    "Sources/Capi/Views/ClipboardHistoryView.swift",
    "Sources/Capi/Views/ActionsPopoverView.swift",
}

INTERACTIVE_NO_TAP_GESTURE_FILES = {
    "Sources/Capi/Views/RootLauncherView.swift",
    "Sources/Capi/Views/ExpandingComposerField.swift",
    "Sources/Capi/Views/ClipboardHistoryView.swift",
    "Sources/Capi/Views/ActionsPopoverView.swift",
    "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
}

FORBIDDEN_SLOP_SYMBOLS = [
    "frontmostContextBar",
    "shouldShowFrontmostContextBar",
    "attachDetectedFrontmostContext",
    "点击附带",
    "点击此处",
    "Click to attach",
    "请用鼠标",
    "随查随到",
    "跨引擎不断流",
    "换引擎不断流",
    "100% 本地",
    "毫秒检索",
    'compactTag("本地记忆")',
    'compactTag("Auto 权限")',
    "感知正常",
    "正在 Auto 权限下读取记忆并执行推理",
    "Kooro 正在思考与输出",
    "正在流式生成",
    "正在思考…",
    "正在输出…",
    "条本地记录",
    "本地记忆库",
    "本地记忆速答",
    "实时输出流",
    "只读采样分析中",
]

VALID_KEY_TOKENS = ("↵", "Esc", "Tab", "⌫", "⌘", "⌃", "⌥", "⇧", "↑", "↓")

REQUIRED_HTML_TOKENS = {
    "--capi-launcher-width": "560px",
    "--capi-launcher-idle-height": "368px",
    "--capi-radius-shell": "22px",
    "--capi-radius-inner": "14px",
    "--capi-radius-icon-tile": "6px",
    "--capi-radius-keycap": "5px",
    "--capi-search-font-size": "15.5px",
    "--capi-panel-opaque": "#252927",
    "--capi-ink": "#F5F7F6",
}


def resolve_repo_root() -> Path:
    override = os.environ.get("KOORO_GUARD_ROOT", "").strip()
    if override:
        return Path(override).resolve()
    return SCRIPT_REPO_ROOT


def to_rel_posix(path: Path, root: Path) -> str:
    try:
        return path.resolve().relative_to(root.resolve()).as_posix()
    except ValueError:
        try:
            return path.relative_to(root).as_posix()
        except ValueError:
            return path.as_posix()


def is_exempt_workspace_path(rel_path: str) -> bool:
    parts = rel_path.split("/")
    for part in parts:
        if part in EXEMPT_PATH_PARTS:
            return True
        if part.startswith("exp-r"):
            return True
    return False


# MARK: - Swift Comment Stripping & Balanced-Brace AST Scanners

def strip_swift_comments_preserving_lines(source: str) -> str:
    chars = list(source)
    n = len(chars)
    out = list(chars)
    i = 0
    while i < n:
        if chars[i] == '"':
            if i + 2 < n and chars[i + 1] == '"' and chars[i + 2] == '"':
                i += 3
                while i < n:
                    if chars[i] == "\\":
                        i += min(2, n - i)
                        continue
                    if i + 2 < n and chars[i] == '"' and chars[i + 1] == '"' and chars[i + 2] == '"':
                        i += 3
                        break
                    i += 1
                continue
            i += 1
            while i < n:
                if chars[i] == "\\":
                    i += min(2, n - i)
                    continue
                ch = chars[i]
                i += 1
                if ch in ('"', "\n"):
                    break
            continue
        if i + 1 < n and chars[i] == "/" and chars[i + 1] == "/":
            while i < n and chars[i] != "\n":
                out[i] = " "
                i += 1
            continue
        if i + 1 < n and chars[i] == "/" and chars[i + 1] == "*":
            out[i] = " "
            out[i + 1] = " "
            i += 2
            depth = 1
            while i < n and depth > 0:
                if i + 1 < n and chars[i] == "/" and chars[i + 1] == "*":
                    depth += 1
                    out[i] = " "
                    out[i + 1] = " "
                    i += 2
                elif i + 1 < n and chars[i] == "*" and chars[i + 1] == "/":
                    depth -= 1
                    out[i] = " "
                    out[i + 1] = " "
                    i += 2
                else:
                    if chars[i] != "\n":
                        out[i] = " "
                    i += 1
            continue
        i += 1
    return "".join(out)


def _skip_quoted_string(chars: list[str], start: int) -> int:
    n = len(chars)
    i = start
    if i + 2 < n and chars[i + 1] == '"' and chars[i + 2] == '"':
        i += 3
        while i < n:
            if chars[i] == "\\":
                i += min(2, n - i)
                continue
            if i + 2 < n and chars[i] == '"' and chars[i + 1] == '"' and chars[i + 2] == '"':
                return i + 3
            i += 1
        return i
    i += 1
    while i < n:
        if chars[i] == "\\":
            i += min(2, n - i)
            continue
        ch = chars[i]
        i += 1
        if ch in ('"', "\n"):
            break
    return i


def _skip_balanced(chars: list[str], open_idx: int, open_ch: str, close_ch: str) -> int:
    n = len(chars)
    if open_idx >= n or chars[open_idx] != open_ch:
        return open_idx
    depth = 0
    i = open_idx
    while i < n:
        ch = chars[i]
        if ch == '"':
            i = _skip_quoted_string(chars, i)
            continue
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return i


def blank_context_menu_blocks(source: str) -> str:
    chars = list(source)
    n = len(chars)

    def blank_after(needle: str, idx: int) -> int | None:
        m = len(needle)
        if idx + m > n:
            return None
        if "".join(chars[idx : idx + m]) != needle:
            return None
        j = idx + m
        while j < n and chars[j].isspace():
            j += 1
        if j < n and chars[j] == "(":
            j = _skip_balanced(chars, j, "(", ")")
            while j < n and chars[j].isspace():
                j += 1
            if j + 1 < n and chars[j] == "-" and chars[j + 1] == ">":
                while j < n and chars[j] != "{":
                    j += 1
        if j >= n or chars[j] != "{":
            return None
        end = _skip_balanced(chars, j, "{", "}")
        for p in range(idx, end):
            if chars[p] != "\n":
                chars[p] = " "
        return end

    i = 0
    while i < n:
        if chars[i] == '"':
            i = _skip_quoted_string(chars, i)
            continue
        if chars[i] == ".":
            end = blank_after(".contextMenu", i)
            if end is not None:
                i = end
                continue
        if chars[i] == "c":
            end = blank_after("contextMenuButtons", i)
            if end is not None:
                i = end
                continue
        i += 1
    return "".join(chars)


def _is_ident_char(ch: str) -> bool:
    return ch.isalnum() or ch == "_"


def extract_standalone_buttons(source: str) -> list[tuple[int, str]]:
    chars = list(source)
    n = len(chars)
    token = "Button"
    tlen = len(token)
    results: list[tuple[int, str]] = []
    line = 1
    i = 0
    while i < n:
        if chars[i] == '"':
            end = _skip_quoted_string(chars, i)
            line += "".join(chars[i:end]).count("\n")
            i = end
            continue
        if chars[i] == "B" and i + tlen <= n and "".join(chars[i : i + tlen]) == token:
            prev_ok = (i == 0) or (not _is_ident_char(chars[i - 1]) and chars[i - 1] != ".")
            j = i + tlen
            while j < n and chars[j] in (" ", "\t", "\n"):
                j += 1
            next_is_call = j < n and chars[j] in ("(", "{")
            if prev_ok and next_is_call:
                cursor = j
                if cursor < n and chars[cursor] == "(":
                    cursor = _skip_balanced(chars, cursor, "(", ")")
                while True:
                    peek = cursor
                    while peek < n and chars[peek].isspace():
                        peek += 1
                    if peek < n and chars[peek] == "{":
                        cursor = _skip_balanced(chars, peek, "{", "}")
                        continue
                    if peek < n and _is_ident_char(chars[peek]):
                        label_end = peek
                        while label_end < n and _is_ident_char(chars[label_end]):
                            label_end += 1
                        if label_end < n and chars[label_end] == ":":
                            brace_peek = label_end + 1
                            while brace_peek < n and chars[brace_peek].isspace():
                                brace_peek += 1
                            if brace_peek < n and chars[brace_peek] == "{":
                                cursor = _skip_balanced(chars, brace_peek, "{", "}")
                                continue
                    break
                while True:
                    peek = cursor
                    while peek < n and chars[peek].isspace():
                        peek += 1
                    if peek >= n or chars[peek] != ".":
                        break
                    name_end = peek + 1
                    while name_end < n and _is_ident_char(chars[name_end]):
                        name_end += 1
                    if name_end <= peek + 1:
                        break
                    cursor = name_end
                    while cursor < n and chars[cursor] in (" ", "\t"):
                        cursor += 1
                    if cursor < n and chars[cursor] == "(":
                        cursor = _skip_balanced(chars, cursor, "(", ")")
                    brace_peek = cursor
                    while brace_peek < n and chars[brace_peek] in (" ", "\t"):
                        brace_peek += 1
                    if brace_peek < n and chars[brace_peek] == "{":
                        cursor = _skip_balanced(chars, brace_peek, "{", "}")
                chain = "".join(chars[i:cursor])
                results.append((line, chain))
                line += chain.count("\n")
                i = cursor
                continue
        if chars[i] == "\n":
            line += 1
        i += 1
    return results


def _line_of_offset(text: str, pos: int) -> int:
    return text.count("\n", 0, pos) + 1


def _is_floating_glass_view(rel_path: str) -> bool:
    return rel_path in FLOATING_GLASS_VIEW_FILES or rel_path.startswith("Sources/Capi/Views/Launcher/")


# MARK: - Core File & Workspace Audit Rules (AG-BRAND-1 .. AG-HTML-9)

def find_phantom_wrapper_stacks_in_spaced_parents(source: str) -> list[tuple[str, str, int]]:
    chars = list(source)
    n = len(chars)
    hits: list[tuple[str, str, int]] = []

    def line_number(idx: int) -> int:
        return source[:idx].count("\n") + 1

    def match_stack(idx: int) -> tuple[str, str, int, int, int] | None:
        for kind in ("VStack", "HStack", "ZStack"):
            tlen = len(kind)
            if idx + tlen > n or "".join(chars[idx : idx + tlen]) != kind:
                continue
            prev_ok = (idx == 0) or (not _is_ident_char(chars[idx - 1]) and chars[idx - 1] != ".")
            if not prev_ok:
                continue
            j = idx + tlen
            if j < n and _is_ident_char(chars[j]):
                continue
            while j < n and chars[j].isspace():
                j += 1
            args = ""
            if j < n and chars[j] == "(":
                arg_end = _skip_balanced(chars, j, "(", ")")
                args = "".join(chars[j + 1 : max(j + 1, arg_end - 1)])
                j = arg_end
                while j < n and chars[j].isspace():
                    j += 1
            if j < n and chars[j] == "{":
                body_end = _skip_balanced(chars, j, "{", "}")
                return kind, args, j + 1, max(j + 1, body_end - 1), body_end
        return None

    def is_zero_spacing_args(args: str) -> bool:
        return bool(re.search(r"\bspacing\s*:\s*0(?:\.0+)?(?=\s*(?:,|$))", args))

    def is_single_branch_conditional_only(body_start: int, body_end: int) -> bool:
        k = body_start
        while k < body_end and chars[k].isspace():
            k += 1
        if k + 2 >= body_end or chars[k] != "i" or chars[k + 1] != "f":
            return False
        if not (chars[k + 2].isspace() or chars[k + 2] == "("):
            return False
        cursor = k + 2
        while cursor < body_end:
            c = chars[cursor]
            if c == '"':
                cursor = _skip_quoted_string(chars, cursor)
                continue
            if c == "{":
                break
            cursor += 1
        if cursor >= body_end or chars[cursor] != "{":
            return False
        tail = _skip_balanced(chars, cursor, "{", "}")
        while tail < body_end and chars[tail].isspace():
            tail += 1
        return tail >= body_end

    def scan_direct_children(parent_kind: str, body_start: int, body_end: int) -> None:
        k = body_start
        while k < body_end:
            c = chars[k]
            if c == '"':
                k = _skip_quoted_string(chars, k)
                continue
            if c == "{":
                k = _skip_balanced(chars, k, "{", "}")
                continue
            if c in ("V", "H", "Z"):
                st = match_stack(k)
                if st is not None:
                    ckind, _, cstart, cend, after_close = st
                    if is_single_branch_conditional_only(cstart, cend):
                        hits.append((parent_kind, ckind, line_number(k)))
                    k = after_close
                    continue
            k += 1

    i = 0
    while i < n:
        if chars[i] == '"':
            i = _skip_quoted_string(chars, i)
            continue
        if chars[i] in ("V", "H"):
            st = match_stack(i)
            if st is not None and not is_zero_spacing_args(st[1]):
                scan_direct_children(st[0], st[2], st[3])
        i += 1
    return hits


def audit_swift_file(rel_path: str, content: str) -> list[str]:
    v: list[str] = []
    stripped = strip_swift_comments_preserving_lines(content)

    # AG-BRAND-1: Zero Capibara strings anywhere in Sources/
    if rel_path.startswith("Sources/") and "Capibara" in content:
        v.append(f"[AG-BRAND-1] User-facing or source 'Capibara' string forbidden in {rel_path}; brand is Kooro.")

    # AG-BRAND-1: Locked 3D Titanium Silver Cube Mascot
    if rel_path == "Sources/Capi/Views/Mascot/MascotRenderer.swift":
        for req in ("0xECEAE3", "0xD1CDC4", "0x9B978E", "0x161817", "dash:", "superP: Double = 3.6"):
            if req not in content:
                v.append(f"[AG-BRAND-1] Locked Titanium Mascot invariant '{req}' missing from MascotRenderer.swift.")
        if re.search(r"\b(?:mouth(?:Path|Rect|Arc|Shape|Curve)?|smile(?:Arc|Mouth)?)\b", stripped, re.IGNORECASE):
            v.append("[AG-BRAND-1] Locked Titanium Mascot must stay mouthless; forbidden mouth/smile identifier found.")

    # AG-ENTRY-2: Double Command (⌘⌘) default Launcher entry lock
    if rel_path == "Sources/CapiCore/Settings/HotkeyBinding.swift":
        if "defaultLauncher: HotkeyBinding = .doubleModifier(.command)" not in stripped:
            v.append("[AG-ENTRY-2] HotkeyBinding.defaultLauncher must remain .doubleModifier(.command) (⌘⌘).")
        if re.search(r"defaultLauncher[^=\n]*=\s*\.(?:keyChord|doubleModifier\(\.(?:option|control|shift))", stripped):
            v.append("[AG-ENTRY-2] Forbidden overwrite of HotkeyBinding.defaultLauncher away from ⌘⌘.")

    if rel_path == "Sources/CapiCore/Settings/CapiPreferences.swift":
        if "launcherHotkey: HotkeyBinding = .defaultLauncher" not in stripped:
            v.append("[AG-ENTRY-2] CapiPreferences.init must default launcherHotkey to .defaultLauncher (⌘⌘).")

    # AG-SLOP-3: Zero AI-slop pills, capabilities badges, or mouse nag bars
    if rel_path.startswith("Sources/Capi/Views/") or rel_path.startswith("Sources/Capi/State/"):
        for sym in FORBIDDEN_SLOP_SYMBOLS:
            if sym in stripped:
                v.append(f"[AG-SLOP-3] Forbidden AI-slop / mouse-nag token '{sym}' in {rel_path}.")

    # AG-KEY-4: Zero tap-gesture / hover-gated shortcuts on interactive surfaces
    is_interactive_surface = rel_path in INTERACTIVE_NO_TAP_GESTURE_FILES or rel_path.startswith("Sources/Capi/Views/Launcher/")
    if is_interactive_surface:
        for bad, desc in (
            (".onTapGesture", ".onTapGesture"),
            ("TapGesture(", "TapGesture("),
            (".onLongPressGesture", ".onLongPressGesture"),
            ("allowsHitTesting(isHovered", "allowsHitTesting(isHovered)"),
            ("allowsHitTesting(hover", "allowsHitTesting(hover)"),
        ):
            if bad in stripped:
                v.append(f"[AG-KEY-4] {desc} forbidden in {rel_path}; use keyboard-accessible Button.")
        if re.search(r"if\s+(?:isHovered|hovered)\b[^\{]*\{[^\}]*\bButton\b", stripped, re.DOTALL):
            v.append(f"[AG-KEY-4] Hover-gated Button forbidden in {rel_path}.")

    if rel_path in KEYBOARD_SURFACE_FILES:
        if "点击" in stripped:
            v.append(f"[AG-KEY-4] '点击' wording forbidden in keyboard-first surface {rel_path}.")
        for m in re.finditer(r'"([^"\\]*(?:\\.[^"\\]*)*)"', stripped):
            lit = m.group(1)
            if "Click" in lit or "click" in lit:
                v.append(f"[AG-KEY-4] Mouse wording '{lit}' forbidden in {rel_path}.")
        if rel_path in ("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift", "Sources/Capi/Views/ClipboardHistoryView.swift"):
            if '"chevron.left"' in stripped or '"arrow.left"' in stripped:
                v.append(f"[AG-KEY-4] Clickable chevron.left/arrow.left back button forbidden in {rel_path}; use passive Esc legend.")
        sanitized = blank_context_menu_blocks(stripped)
        buttons = extract_standalone_buttons(sanitized)
        if rel_path == "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift":
            if buttons:
                v.append(f"[AG-KEY-4] LauncherStageDetailViews.swift must have 0 standalone Buttons (found {len(buttons)} at line {buttons[0][0]}); use StageKeycapFooterBar.")
        else:
            for line_no, chain in buttons:
                if ".capiKeyboardBinding(" not in chain:
                    v.append(f"[AG-KEY-4] Standalone Button at {rel_path}:{line_no} lacks .capiKeyboardBinding(\"...\").")
        for m in re.finditer(r'(?:\.capiKeyboardBinding\(|shortcut:\s*)"([^"]+)"', stripped):
            arg = m.group(1)
            if not any(tok in arg for tok in VALID_KEY_TOKENS):
                v.append(f"[AG-KEY-4] Declared shortcut '{arg}' in {rel_path} lacks a valid key token.")

    if rel_path == "Sources/Capi/State/CapiAppModel.swift":
        if re.search(r'ContextualAction\([^\)]*shortcut:\s*""', stripped, re.DOTALL):
            v.append("[AG-KEY-4] ContextualAction with empty shortcut:\"\" found in CapiAppModel.swift.")

    # AG-GLASS-5: Zero Black Rim, Single-Sheet L1 Glass, Zero Nested Glass or Segmented/Borderless Chrome
    if rel_path == "Sources/Capi/App/LauncherPanel.swift":
        if "self.hasShadow = false" not in stripped:
            v.append("[AG-GLASS-5] LauncherPanel must set self.hasShadow = false.")
        if "self.hasShadow = true" in stripped:
            v.append("[AG-GLASS-5] self.hasShadow = true causes 1pt WindowServer solid black outer rim.")
        if "animator().setFrame" in stripped:
            v.append("[AG-MOTION-6] animator().setFrame causes bottom-left bounce; use top-pinned curtain resize.")

    if rel_path.startswith("Sources/"):
        if rel_path != "Sources/Capi/Theme/LauncherSurfaceTheme.swift" and re.search(r"\.glassEffect\s*\(", stripped):
            v.append(f"[AG-GLASS-5] Nested .glassEffect(...) forbidden outside LauncherSurfaceTheme.swift ({rel_path}).")
        if re.search(r"(?:\.glassEffect\(\s*\.clear\b|\bGlass\.clear\b)", stripped):
            v.append(f"[AG-GLASS-5] Glass.clear forbidden in {rel_path}; use .regular.")
    if rel_path.startswith("Sources/Capi/Views/") and rel_path != "Sources/Capi/Views/Notification/CapiNotificationBanner.swift":
        if re.search(r"\bNSGlassEffectView\b", stripped):
            v.append(f"[AG-GLASS-5] NSGlassEffectView forbidden in {rel_path}; restricted to CapiNotificationBanner.")

    if _is_floating_glass_view(rel_path):
        for bad in (
            "wellBackgroundShape",
            "wellStrokeShape",
            ".pickerStyle(.segmented)",
            ".menuStyle(.borderlessButton)",
            ".capiSystemButton",
            "snapshotScopePill",
        ):
            if bad in stripped:
                v.append(f"[AG-GLASS-5] Forbidden control/box-in-box pattern '{bad}' in {rel_path}.")
        if re.search(r"\.buttonStyle\(\s*\.glass(?:Prominent)?\b", stripped):
            v.append(f"[AG-GLASS-5] .buttonStyle(.glass*) forbidden inside L1 glass shell ({rel_path}).")
        for m in re.finditer(r"cornerRadius:\s*([0-9]+(?:\.[0-9]+)?)", stripped):
            if float(m.group(1)) > 2.0:
                v.append(f"[AG-GLASS-5] Hardcoded cornerRadius:{m.group(1)}pt in {rel_path}:{_line_of_offset(stripped, m.start())}; use CapiRadius.*.")

    # AG-MOTION-6: Zero raw animations, zero weight jitter, zero hand-drawn Canvas/Path outside MascotRenderer, 120fps scroll & top-pin
    if rel_path.startswith("Sources/Capi/Views/"):
        if re.search(r"\.(?:spring|easeInOut|easeOut|easeIn|linear|interpolatingSpring|bouncy|snappy|smooth)\(", stripped):
            v.append(f"[AG-MOTION-6] Raw Animation literal in {rel_path}; route through CapiMotion.")
        if re.search(r"weight:\s*(?:isSelected|isActive|selected|hovered|isHovered)\b\s*\?", stripped):
            v.append(f"[AG-MOTION-6] Font-weight jitter on selection/hover forbidden in {rel_path}.")
        if rel_path != "Sources/Capi/Views/Mascot/MascotRenderer.swift":
            if re.search(r"\b(?:Canvas|Path)\s*[\(\{]", stripped):
                v.append(f"[AG-GLASS-5] Hand-drawn Canvas/Path forbidden in {rel_path}; use official SF Symbols or NSWorkspace icons.")

    if rel_path == "Sources/Capi/State/CapiAppModel.swift":
        if "static let canonicalLauncherIdleHeight" not in stripped:
            v.append("[AG-MOTION-6] CapiAppModel must define static let canonicalLauncherIdleHeight.")
        m = re.search(r"func notifyDesiredPanelHeight\(\).*?private func flushDesiredPanelSize\(\)", stripped, re.DOTALL)
        if m and "Task.yield()" in m.group(0):
            v.append("[AG-MOTION-6] notifyDesiredPanelHeight() must stay synchronous (no Task.yield()).")

    if rel_path == "Sources/Capi/Views/RootLauncherView.swift":
        for req in ("LazyVStack(", "NSView.boundsDidChangeNotification", "NSScrollView.didLiveScrollNotification", "ScrollHoverTracker"):
            if req not in stripped:
                v.append(f"[AG-MOTION-6] Missing 120fps scroll requirement '{req}' in RootLauncherView.swift.")
        for bad in ("value: itemIDs", "value: idleContentKind", 'matchedGeometryEffect(id: "launcherSel"', "@State private var scrollHoverSuppressedUntil", "appShortcutDigit(for:"):
            if bad in stripped:
                v.append(f"[AG-MOTION-6] Forbidden jitter/scroll pattern '{bad}' in RootLauncherView.swift.")

    # AG-TCC-MENU-7: TCC ghost-entry recovery, warning toast contrast, menu bar shortcuts
    if rel_path == "Sources/Capi/System/PasteService.swift":
        for req in ("tccutil", '"com.kooro.app"', "isRunningUnderAutomatedTest", "AXIsProcessTrusted()"):
            if req not in stripped:
                v.append(f"[AG-TCC-MENU-7] PasteService.swift missing ad-hoc TCC guard/recovery token '{req}'.")

    if rel_path == "Sources/Capi/State/CapiAppModel.swift":
        for req in ('"com.apple.accessibility.api"', "enum LauncherToastStyle", "func effectiveWindowSnapBinding("):
            if req not in stripped:
                v.append(f"[AG-TCC-MENU-7] CapiAppModel.swift missing permission/snap contract '{req}'.")

    if rel_path == "Sources/Capi/Views/CapiPanelRootView.swift":
        for req in ('"exclamationmark.triangle.fill"', "statusToastStyle == .warning"):
            if req not in stripped:
                v.append(f"[AG-TCC-MENU-7] CapiPanelRootView.swift missing warning toast distinction '{req}'.")

    if rel_path == "Sources/Capi/App/AppDelegate.swift":
        for req in ("func buildStatusBarContextMenu() -> NSMenu", "applyMenuShortcut", "windowSnapSubmenu", 'keyEquivalent: "m"', 'keyEquivalent: ","', 'keyEquivalent: "q"'):
            if req not in stripped:
                v.append(f"[AG-TCC-MENU-7] AppDelegate.swift missing menu bar shortcut requirement '{req}'.")

    # AG-DI-8: Apple Dynamic Island (HIG-LA / API-DI) on any Swift island/notch view
    lower_name = Path(rel_path).name.lower()
    if rel_path.startswith("Sources/Capi/Views/") and any(k in lower_name for k in ("notch", "island", "liveactivity")):
        if not any(tok in stripped for tok in ("0x000000", "Color.black", ".black")):
            v.append(f"[AG-DI-8] {rel_path} must fuse with pure #000000 black.")
        if "compactLeading" not in stripped or "compactTrailing" not in stripped:
            v.append(f"[AG-DI-8] {rel_path} must define compactLeading and compactTrailing.")
        if "expanded" not in stripped and "DynamicIslandExpandedRegion" not in stripped:
            v.append(f"[AG-DI-8] {rel_path} must define Apple expanded regions.")
        for bad in ("ScrollView", "LazyVStack", "List(", "List {", "TextField", "Divider()", "Toggle("):
            if bad in stripped:
                v.append(f"[AG-DI-8] Forbidden multi-row/scroll control '{bad}' inside Dynamic Island ({rel_path}).")
        btn_count = len(re.findall(r"\bButton\s*[\(\{]", stripped))
        if btn_count > 2:
            v.append(f"[AG-DI-8] Dynamic Island allows <= 2 capsule Buttons (found {btn_count} in {rel_path}).")

    # AG-LOAD-10: Single-source-of-truth loading indicators (never duplicate top strip + inline card)
    if rel_path == "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift":
        if "backgroundOnlyWorkers" not in stripped or "streamingInlineWorker" not in stripped:
            v.append("[AG-LOAD-10] MenuBarCockpitView must deduplicate inline worker via streamingInlineWorker/backgroundOnlyWorkers.")
        if "!resolvedActiveWorkers.isEmpty" in stripped or "ForEach(resolvedActiveWorkers)" in stripped:
            v.append("[AG-LOAD-10] MenuBarCockpitView activeWorkersStrip must use backgroundOnlyWorkers instead of resolvedActiveWorkers.")
        if "HStack(alignment: isSingleLineComposer ? .center : .bottom" not in stripped:
            v.append("[AG-ALIGN-11] MenuBarCockpitView composer HStack must align single-line rows via isSingleLineComposer ? .center : .bottom.")

    # AG-ALIGN-11: Phantom conditional wrapper stacks & optical input centering across Views
    if rel_path.startswith("Sources/Capi/Views/"):
        for parent_kind, child_kind, line_no in find_phantom_wrapper_stacks_in_spaced_parents(stripped):
            v.append(
                f"[AG-ALIGN-11] Phantom single-branch conditional '{child_kind}' wrapper inside spaced '{parent_kind}' at {rel_path}:{line_no} injects asymmetric gap."
            )

    if rel_path == "Sources/Capi/Views/ExpandingComposerField.swift":
        if "opticalBaselineOffset" not in stripped or stripped.count(".baselineOffset: opticalBaselineOffset") < 2:
            v.append("[AG-ALIGN-11] CapiComposerTextView in ExpandingComposerField.swift must apply .baselineOffset: opticalBaselineOffset in both typingAttributes and draw(_:) placeholder.")

    if rel_path == "Sources/Capi/Views/SearchTextField.swift":
        for req in ("class CapiCenteredTextFieldCell", "drawingRect(forBounds:", "CapiCenteredTextFieldCell.self"):
            if req not in stripped:
                v.append(f"[AG-ALIGN-11] SearchTextField.swift missing vertically centered NSTextFieldCell contract '{req}'.")

    # AG-MOTION-12: Gate G-19 Zero-Flash Delete & Top-Pinned Resize Contract
    if rel_path == "Sources/Capi/Views/CapiPanelRootView.swift":
        if ".frame(width: scaledCardWidth, height: scaledCardHeight, alignment: .top)" not in stripped:
            v.append("[AG-MOTION-12] CapiPanelRootView.swift must pin outer container frame with alignment: .top.")
        for bad in ("value: model.desiredPanelHeight", "value: model.desiredPanelWidth", "value: model.surfaceMode"):
            if bad in stripped:
                v.append(f"[AG-MOTION-12] CapiPanelRootView.swift must not animate '{bad}' (causes bottom-origin delete flash).")

    if rel_path == "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift":
        for bad in ("value: model.isAgentComposeIntent", "value: trailingWellAction"):
            if bad in stripped:
                v.append(f"[AG-MOTION-12] LauncherSearchWellView.swift must not animate '{bad}' (ghost overlap on delete).")

    if rel_path == "Sources/Capi/Views/RootLauncherView.swift":
        for bad in ("value: model.launcherStageMode", "value: model.quickNotePayload"):
            if bad in stripped:
                v.append(f"[AG-MOTION-12] RootLauncherView.swift must not animate '{bad}'.")

    if rel_path == "Sources/Capi/App/LauncherPanel.swift":
        m = re.search(r"func updateSizeKeepingTopCenter\(.*?func updateHeightKeepingTopEdge\(", stripped, re.DOTALL)
        if m:
            body = m.group(0)
            if "CATransaction.setDisableActions(true)" not in body or "Task.sleep" in body:
                v.append("[AG-MOTION-12] LauncherPanel.updateSizeKeepingTopCenter must disable CATransaction actions without Task.sleep.")

    if rel_path == "Sources/Capi/State/CapiAppModel.swift":
        if "wasAgentIntent && trimmed.count >= 8" in stripped:
            v.append("[AG-MOTION-12] CapiAppModel must preserve active compose across CJK backspaces instead of dropping at count < 8.")

    # AG-LIQ-21: Apple macOS 26 GlassEffectContainer morphing & Grok Bot active fastLoading state
    if rel_path == "Sources/Capi/Theme/LauncherSurfaceTheme.swift":
        for req in ("GlassEffectContainer(", ".glassEffectID(", ".glassEffectTransition("):
            if req not in stripped:
                v.append(f"[AG-LIQ-21] LauncherSurfaceTheme.swift missing native macOS 26 Liquid Glass morph API '{req}'.")

    if rel_path == "Sources/Capi/Views/Mascot/MascotController.swift":
        m_tl = re.search(r"let hasActiveTimeline\s*=.*?if !hasActiveTimeline", stripped, re.DOTALL)
        if not m_tl or "behaviorContext.stage == .fastLoading" not in m_tl.group(0):
            v.append("[AG-LIQ-21] MascotController.swift must keep behaviorContext.stage == .fastLoading active in hasActiveTimeline (no frozen loading mascot).")

    if rel_path == "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift":
        for req in ("FastGrokLoadingPulseView", "FastThreadIntrinsicHeightKey"):
            if req not in stripped:
                v.append(f"[AG-LIQ-21] LauncherStageDetailViews.swift missing Grok loading/hugging component '{req}'.")
        m_avatar = re.search(r"struct FastStageMascotAvatarView.*?(?=private struct FastGrokLoadingPulseView)", stripped, re.DOTALL)
        if m_avatar and ("Circle(" in m_avatar.group(0) or "k-mascot-halo" in m_avatar.group(0)):
            v.append("[AG-LIQ-22] FastStageMascotAvatarView must render bare TitaniumMascotView without a blue Circle() halo.")

    if rel_path == "Sources/Capi/Views/Mascot/MascotController.swift":
        m_fl = re.search(r"case\s+\.fastLoading:.*?case\s+\.fastSettled", stripped, re.DOTALL)
        if m_fl:
            for sq_m in re.finditer(r"targetSquint\s*=\s*([0-9]*\.?[0-9]+)", m_fl.group(0)):
                if float(sq_m.group(1)) >= 0.40:
                    v.append(f"[AG-LIQ-22] MascotController .fastLoading targetSquint={sq_m.group(1)} >= 0.40 squashes pill eyes; keep <= 0.35.")

    # AG-APP-24: Live application directory discovery & fork/shared CFBundleIdentifier resilience
    if rel_path == "Sources/Capi/State/CapiAppModel.swift":
        for req in ("AppDirectoryWatcher", "rescanApplicationsIfChangedAsync", "directoryFingerprint()"):
            if req not in stripped:
                v.append(f"[AG-APP-24] CapiAppModel.swift missing live app discovery requirement '{req}'.")

    if rel_path == "Sources/CapiCore/Apps/AppScanner.swift":
        for req in ("func directoryFingerprint()", "seenResolvedPaths", "seenBundleIDNames"):
            if req not in stripped:
                v.append(f"[AG-APP-24] AppScanner.swift missing fingerprint/fork-safe dedup requirement '{req}'.")
        if "item.bundleIdentifier?.lowercased() ?? resolvedPath.lowercased()" in stripped:
            v.append("[AG-APP-24] AppScanner.swift must not drop distinct apps sharing CFBundleIdentifier (e.g. Devin.app vs Windsurf).")

    # AG-PERM-25: Permission-First Policy (ask user directly via official macOS prompts; forbid lossy permission-bypass fallbacks)
    if rel_path == "Sources/Capi/System/WindowSwitcherEventTap.swift":
        for bad in ("RegisterEventHotKey", "installCarbonFallback", "Carbon.HIToolbox"):
            if bad in stripped:
                v.append(f"[AG-PERM-25] WindowSwitcherEventTap.swift must not use lossy permission-bypass fallback '{bad}'; request Accessibility directly and use CGEventTap.")
        for req in ("CGEvent.tapCreate", ".cghidEventTap"):
            if req not in stripped:
                v.append(f"[AG-PERM-25] WindowSwitcherEventTap.swift missing required HID CGEventTap token '{req}'.")

    if rel_path == "Sources/Capi/System/WindowSwitcherController.swift":
        for req in ("requestAccessibilityPermission", "CGRequestScreenCaptureAccess", "WindowScreenRecordingAccess.isGranted()", "WindowScreenRecordingAccess.triggerSystemPermissionPrompt()"):
            if req not in stripped:
                v.append(f"[AG-PERM-25] WindowSwitcherController.swift must directly raise the native permission prompt via '{req}' instead of silently degrading or hijacking System Settings.")
        if "isGranted() || WindowScreenRecordingAccess.hasTCCEntry()" in stripped:
            v.append("[AG-PERM-26] WindowSwitcherController.swift must never gate background ScreenCapture prewarm on hasTCCEntry(); stale ad-hoc TCC rows cause repeated macOS Screen Recording dialogs.")

    if rel_path == "Sources/Capi/System/WindowSwitcherService.swift":
        if "isGranted() || WindowScreenRecordingAccess.hasTCCEntry()" in stripped:
            v.append("[AG-PERM-26] WindowSwitcherService.swift must never gate SCShareableContent/thumbnail capture on hasTCCEntry(); stale ad-hoc TCC rows trigger repeated macOS Screen Recording prompts.")

    return v


def audit_html_file(rel_path: str, content: str) -> list[str]:
    v: list[str] = []

    if 'data-kooro-prototype="v1"' not in content:
        v.append(f'[AG-HTML-9] {rel_path} missing required marker attribute data-kooro-prototype="v1".')

    for token_name, expected in REQUIRED_HTML_TOKENS.items():
        pat = re.compile(rf"{re.escape(token_name)}\s*:\s*{re.escape(expected)}\b", re.IGNORECASE)
        if not pat.search(content):
            v.append(f"[AG-HTML-9] {rel_path} missing 1:1 CapiCore token declaration '{token_name}: {expected}'.")

    for req in (
        "⌘⌘",
        "mascot_",
        "kooro-launcher",
        "kooro-search-input",
        "kooro-clipboard-pill",
        "kooro-agent-row2",
        "k-user-bubble",
        "k-agent-turn",
        "k-agent-answer",
        "k-followup-composer",
        "kooro-stage-footer",
        "keystrokeProOverlay",
        "window.__KOORO_FLOW__",
    ):
        if req not in content:
            v.append(f"[AG-HTML-9] {rel_path} missing required 1:1 component/flow marker '{req}'.")

    for phase in ('"summon"', '"input"', '"process"', '"result"'):
        if phase not in content and phase.replace('"', "'") not in content:
            v.append(f"[AG-HTML-9] {rel_path} missing lifecycle phase literal {phase}.")

    for bad in (
        "⌥Space",
        "⌥ Space",
        "Option+Space",
        ".kb-deck",
        "sys_kooro.png",
        "#050608",
        "notch-drawer",
        "nd-check",
        "nd-row",
        'type="checkbox"',
        "随查随到",
        "100% 本地",
        "跨引擎不断流",
        "换引擎不断流",
        "本地记忆",
        "毫秒检索",
        "感知正常",
        "rgba(40, 44, 42",
        "rgba(40,44,42",
        "#262c2a",
        "#262C2A",
        "Claude ⌄",
        "Auto ⌄",
        "⚡ 快答",
        ">↑<",
        ">ılı<",
        ">⎘<",
    ):
        if bad in content:
            v.append(f"[AG-HTML-9] Forbidden pattern '{bad}' in {rel_path}.")

    if re.search(r"\.kooro-mascot-img\s*\{[^}]*\bwidth:\s*(?:2\d|30|31)px", content):
        v.append(f"[AG-HTML-10] {rel_path} .kooro-mascot-img shrunk <=31px; must match 36px Kooro SearchWell mascot.")

    launcher_css = re.search(r"\.kooro-launcher\s*\{([^}]*)\}", content)
    if launcher_css and "backdrop-filter" in launcher_css.group(1):
        body_css = launcher_css.group(1)
        if "border:" not in body_css and "border-top" not in body_css:
            v.append(f"[AG-HTML-10] {rel_path} .kooro-launcher glass shell missing 1px specular border rim.")

    if re.search(r"expectsProcessStage\s*:\s*true", content) and "追问…" not in content:
        v.append(f"[AG-HTML-10] {rel_path} must clear submitted query to '追问…' placeholder in process/result stage.")

    # AG-HTML-11: Pure scale(1.0) dissolve, live 3D Canvas mascot, 1-char emptyMatch, & conversational fast stage
    if "translateX(-50%) scale(" in content:
        v.append(f"[AG-HTML-11] Forbidden scale() transform on .kooro-launcher in {rel_path}; real LauncherPanel uses pure scale(1.0) alpha fade.")
    if re.search(r"expectsProcessStage\s*:\s*true", content):
        missing_11 = [tok for tok in ("kooro-mascot-canvas", "未找到匹配应用", "k-user-bubble", "k-agent-turn", "k-stream-caret", "k-followup-composer") if tok not in content]
        if missing_11:
            v.append(f"[AG-HTML-11] {rel_path} missing 1:1 fidelity elements {missing_11}.")

    # AG-HTML-12: Unhurried human-readable pacing, inter-scene 转幕 curtain, & speed/loop controls (Gate G-16.J)
    if "window.__KOORO_FLOW__" in content:
        missing_12 = [tok for tok in ("transitionDwellMs", "seekTransition", "sceneCurtainBanner", "loopModeBtn", "k-speed-btn") if tok not in content]
        if missing_12:
            v.append(f"[AG-HTML-12] {rel_path} missing smooth 转幕/speed controls {missing_12}.")
        for dur_str in re.findall(r"durationMs\s*:\s*(\d+)", content):
            if int(dur_str) < 9500:
                v.append(f"[AG-HTML-12] {rel_path} has rushed scenario durationMs:{dur_str} (< 9500ms); must keep readable human pacing.")
                break

    # AG-HTML-13: Gate G-20 / G-16.K Zero Self-Explanatory UI & Pitch Deck Ban
    for meta_slop in (
        "正在流式生成",
        "正在思考",
        "正在输出",
        "条本地记录",
        "本地记忆库",
        "本地记忆速答",
        "实时输出流",
        "只读采样分析中",
        "logic-grid",
        "logic-card",
        "零闪烁删空",
        "全程不打断",
        "不抢编辑器",
        "全程零抢焦点",
    ):
        if meta_slop in content:
            v.append(f"[AG-HTML-13] Forbidden self-explanatory UI / meta-pitch pattern '{meta_slop}' in {rel_path}.")

    # AG-HTML-14: Gate G-21 Apple Liquid Glass WebGL optical lens & Grok Bot neural loader
    if launcher_css:
        bg_rgba = re.search(r"background\s*:\s*rgba\([^,]+,[^,]+,[^,]+,\s*([0-9]*\.?[0-9]+)\s*\)", launcher_css.group(1))
        if bg_rgba:
            alpha = float(bg_rgba.group(1))
            if alpha >= 0.85:
                v.append(
                    f"[AG-HTML-14] {rel_path} .kooro-launcher background alpha {alpha:.2f} >= 0.85 destroys optical Liquid Glass translucency; use 0.42..0.82."
                )
    if re.search(r"expectsProcessStage\s*:\s*true", content):
        missing_14 = [tok for tok in ("k-grok-loader", "k-grok-node", "kooro-liquid-glass-canvas") if tok not in content]
        if missing_14:
            v.append(f"[AG-HTML-14] {rel_path} missing Grok Bot loading / Apple Liquid Glass WebGL tokens {missing_14}.")

    # AG-HTML-15: Gate G-22 Optical Liquid Glass (Snell/dispersion/Gaussian/Fresnel), zero broken SVG-in-backdrop-filter & purple wash, 1:1 MascotRenderer & parity
    for bad_opt in (
        "backdrop-filter: url(#",
        "backdrop-filter:url(#",
        "<feTurbulence",
        "#7B61FF",
        "#8B68FF",
        "#9D70FF",
        "rgba(164, 114, 248",
        "rgba(144, 112, 255",
        "k-mascot-halo",
        "rgba(255, 255, 255, 0.46)",
        "const fov =",
    ):
        if bad_opt in content:
            v.append(f"[AG-HTML-15] {rel_path} contains forbidden fake glass/purple/mascot token '{bad_opt}'.")

    if re.search(r"expectsProcessStage\s*:\s*true", content):
        missing_15 = [
            tok
            for tok in (
                "kooro-liquid-glass-canvas",
                "refract(",
                "sdSuperellipse",
                "etaR",
                "etaG",
                "etaB",
                "fresnel",
                "__KOORO_GLASS_DIAG__",
                "rgba(28, 30, 28, 0.22)",
                "superPoint",
                "剪贴板历史",
            )
            if tok not in content
        ]
        if missing_15:
            v.append(f"[AG-HTML-15] {rel_path} missing WebGL Liquid Glass shader or 1:1 Mascot/Idle parity tokens {missing_15}.")

    # AG-HTML-16: Gate G-23 non-gameable anatomy & anti-slop pre-write interlocks
    if re.search(r"expectsProcessStage\s*:\s*true", content):
        missing_16 = [tok for tok in ("k-route-track", "k-turn-sparkle", "<kbd") if tok not in content]
        if missing_16:
            v.append(f"[AG-HTML-16] {rel_path} missing 1:1 native anatomy tokens {missing_16} (single route track, historical turn sparkle, discrete <kbd> keycaps).")
        active_route_css = re.search(r"\.k-route-opt\.active\s*\{([^}]*)\}", content)
        if active_route_css and re.search(r"(?:#007aff|#0a84ff|0,\s*122,\s*255|10,\s*132,\s*255)", active_route_css.group(1), re.IGNORECASE):
            v.append(f"[AG-HTML-16] {rel_path} .k-route-opt.active must use neutral pillActiveBg (never blue; keep blue solely on .k-send-circle).")
        if re.search(r"""<input\b[^>]*type=["']range["']""", content) and not re.search(r"(?:-webkit-)?appearance\s*:\s*none", content):
            v.append(f"[AG-HTML-16] {rel_path} raw <input type='range'> without custom appearance:none styling is forbidden.")
        footer_block = re.search(r'class=["\'][^"\']*kooro-stage-footer[^"\']*["\'][^>]*>(.*?)</div>', content, re.DOTALL)
        if footer_block and "⌥↵" in footer_block.group(1):
            v.append(f"[AG-HTML-16] {rel_path} .kooro-stage-footer uses wrong '⌥↵' shortcut; real LauncherFastStageFooterView uses '⌘↵ 转后台'.")

    # AG-HTML-17: Gate G-25 single-layer L1 WebGL glass, 1:1 emptyAppMatch card, isotropic DPR resize, and stage-first ordering
    if "kooro-liquid-glass-canvas" in content and re.search(r"expectsProcessStage\s*:\s*true", content):
        if launcher_css:
            lbody = launcher_css.group(1)
            bg_m = re.search(r"background\s*:\s*rgba\([^,]+,[^,]+,[^,]+,\s*([0-9]*\.?[0-9]+)\s*\)", lbody)
            if bg_m and float(bg_m.group(1)) > 0.05:
                v.append(f"[AG-HTML-17] {rel_path} .kooro-launcher stacks CSS background alpha {bg_m.group(1)} over WebGL glass; use transparent single-sheet L1 glass.")
            if re.search(r"(?:^|;|\s)border\s*:\s*[1-9]\d*(?:\.\d+)?px", lbody):
                v.append(f"[AG-HTML-17] {rel_path} .kooro-launcher stacks CSS border over WebGL rim; let WebGL Fresnel render the sole specular rim.")
        missing_17 = [tok for tok in ("k-empty-card", "ResizeObserver") if tok not in content]
        if missing_17:
            v.append(f"[AG-HTML-17] {rel_path} missing G-25 1:1 fidelity markers {missing_17} (top-aligned emptyAppMatch card & isotropic DPR resize).")
        pos_ctrl = content.find('<div class="proto-controls"')
        pos_stage = content.find('<div class="proto-stage"')
        if pos_ctrl != -1 and pos_stage != -1 and pos_ctrl < pos_stage:
            v.append(f"[AG-HTML-17] {rel_path} places .proto-controls before .proto-stage; hero spotlight stage must lead at top with sleek controls below.")

        # AG-HTML-18: Gate G-26 sigma~=14px half-res Liquid Glass optical transmittance (ban quarter-res 85px over-blur & chroma desaturation)
        if re.search(r"target[WH]\s*>>\s*2", content):
            v.append(f"[AG-HTML-18] {rel_path} uses quarter-resolution '>> 2' blur FBOs that crush background shapes into sigma=85px flat gray soup; use half-res '>> 1' with sigma~=14px.")
        desat_m = re.search(r"mix\s*\(\s*vec3\s*\(\s*luma(?:Val)?\s*\)\s*,\s*lensRGB\s*,\s*([0-9]*\.?[0-9]+)\s*\)", content)
        if desat_m and float(desat_m.group(1)) < 0.75:
            v.append(f"[AG-HTML-18] {rel_path} heavily desaturates frosted glass (mix factor {desat_m.group(1)} < 0.75), turning colored windows flat gray.")
        tint_m = re.search(r"mix\s*\([^,]+,\s*obsidianTint\s*,\s*([0-9]*\.?[0-9]+)\s*\)", content)
        if tint_m and float(tint_m.group(1)) >= 0.50:
            v.append(f"[AG-HTML-18] {rel_path} over-mixes opaque obsidianTint ({tint_m.group(1)} >= 0.50), hiding desktop translucency.")

    if "notch-island" in content or "dynamic-island" in content:
        if "#000000" not in content:
            v.append(f"[AG-DI-8] Dynamic Island in {rel_path} must fuse with pure #000000 black.")
        for di_req in (
            "di-ear",
            "di-compact-leading",
            "di-compact-trailing",
            "di-expanded-leading",
            "di-expanded-trailing",
            "di-expanded-center",
            "di-expanded-bottom",
        ):
            if di_req not in content:
                v.append(f"[AG-DI-8] Dynamic Island in {rel_path} missing Apple HIG region '{di_req}'.")
        for m in re.finditer(r"\.(?:notch-island|dynamic-island)(?:\.expanded)?\s*\{([^\}]*)\}", content):
            block = m.group(1)
            if "border: 1px" in block or "border:1px" in block or "border-color:" in block:
                v.append(f"[AG-DI-8] Dynamic Island CSS in {rel_path} must have 0pt outer border.")

    return v


def audit_doc_or_script_file(rel_path: str, content: str) -> list[str]:
    v: list[str] = []

    if rel_path == "scripts/build_kooro.sh":
        for req in ("Kooro.app", "com.kooro.app", "0xEC", "0xD1", "0x9B", "0x16", "setLineDash", "OLD_CDHASH", "NEW_CDHASH", "tccutil reset Accessibility com.kooro.app", "tccutil reset ScreenCapture com.kooro.app", "lsregister -u", "open -g /Applications/Kooro.app"):
            if req not in content:
                v.append(f"[AG-BRAND-1 / AG-TCC-MENU-7 / AG-PERM-26] scripts/build_kooro.sh missing required safeguard '{req}'.")
        if re.search(r"\bopen\s+/Applications/Kooro\.app\b", content):
            v.append("[AG-FOCUS-23] scripts/build_kooro.sh must use 'open -g /Applications/Kooro.app' so app launch never steals foreground focus.")

    if rel_path in (".github/workflows/ci.yml", "README.md", "CONTRIBUTING.md"):
        if "Capi.app" in content:
            v.append(f"[AG-BRAND-1] Stale bundle reference 'Capi.app' forbidden in {rel_path}; use Kooro.app.")
        if "build_app.sh" in content:
            v.append(f"[AG-BRAND-1] Stale script reference 'build_app.sh' forbidden in {rel_path}; use build_kooro.sh.")
        if "Kooro.app" not in content:
            v.append(f"[AG-BRAND-1] {rel_path} must reference Kooro.app.")

    if rel_path == ".github/workflows/ci.yml":
        for req in ("build_kooro.sh", "--smoke-test", "--verify-uiux-gates", "agent_guard.py"):
            if req not in content:
                v.append(f"[AG-BRAND-1] .github/workflows/ci.yml missing required gate '{req}'.")

    if rel_path == "Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md":
        for req in ("liquidglassdesign.com", "G-22", "G-23", "refract("):
            if req not in content:
                v.append(f"[AG-LIQ-22] LIQUID_GLASS_HIG_STANDARD.md missing optical Liquid Glass Gate G-22/G-23 token '{req}'.")

    if rel_path in ("AGENTS.md", "Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md", "README.md", "CLAUDE.md"):
        if "⌘⌘" not in content:
            v.append(f"[AG-ENTRY-2] {rel_path} must document canonical Double Command trigger ⌘⌘.")
        for bad in ("⌥Space Spotlight", "⌥Space 启动器", "Option+Space"):
            if bad in content:
                v.append(f"[AG-ENTRY-2] Forbidden launcher trigger '{bad}' found in {rel_path}; core entry is ⌘⌘.")

    return v


def audit_file_content(rel_path: str, content: str, force_check: bool = False) -> list[str]:
    norm = rel_path.replace("\\", "/").lstrip("./")
    if not force_check and is_exempt_workspace_path(norm):
        return []

    lower = norm.lower()
    if lower.endswith(".swift"):
        return audit_swift_file(norm, content)
    if lower.endswith(".html") or lower.endswith(".htm"):
        return audit_html_file(norm, content)
    return audit_doc_or_script_file(norm, content)


def audit_workspace(root: Path) -> list[str]:
    failures: list[str] = []

    required_files = [
        "Sources/Capi/Views/Mascot/MascotRenderer.swift",
        "Sources/Capi/App/LauncherPanel.swift",
        "Sources/Capi/App/AppDelegate.swift",
        "Sources/Capi/State/CapiAppModel.swift",
        "Sources/Capi/System/PasteService.swift",
        "Sources/Capi/System/WindowSwitcherEventTap.swift",
        "Sources/Capi/System/WindowSwitcherController.swift",
        "Sources/Capi/Views/CapiPanelRootView.swift",
        "Sources/Capi/Views/RootLauncherView.swift",
        "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift",
        "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift",
        "Sources/CapiCore/Apps/AppScanner.swift",
        "Sources/CapiCore/Apps/AppDirectoryWatcher.swift",
        "Sources/CapiCore/Settings/HotkeyBinding.swift",
        "Sources/CapiCore/Settings/CapiPreferences.swift",
        "scripts/build_kooro.sh",
        "AGENTS.md",
        "CLAUDE.md",
        "README.md",
        "CONTRIBUTING.md",
        ".github/workflows/ci.yml",
        "Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md",
    ]

    seen: set[str] = set()
    candidates: list[Path] = []
    for rel in required_files:
        p = root / rel
        if p.is_file():
            candidates.append(p)
            seen.add(rel)

    for sub in ("Sources", ".private"):
        base = root / sub
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in EXEMPT_PATH_PARTS and not d.startswith("exp-r"))
            for fname in sorted(filenames):
                full = Path(dirpath) / fname
                rel = to_rel_posix(full, root)
                if rel in seen:
                    continue
                if full.suffix.lower() in (".swift", ".html", ".htm", ".md"):
                    candidates.append(full)
                    seen.add(rel)

    for full in candidates:
        rel = to_rel_posix(full, root)
        try:
            text = full.read_text(encoding="utf-8")
        except Exception as exc:
            failures.append(f"[READ-ERR] Could not read {rel}: {exc}")
            continue
        failures.extend(audit_file_content(rel, text, force_check=False))

    return failures


# MARK: - Prototype Stamp & Script Runner

def _stamp_entry_for(abs_html: Path) -> str | None:
    try:
        st = abs_html.stat()
    except OSError:
        return None
    return f"{abs_html.resolve()}|{st.st_size}|{st.st_mtime_ns}"


def write_prototype_stamp(abs_html: Path) -> None:
    entry = _stamp_entry_for(abs_html)
    if not entry:
        return
    resolved = str(abs_html.resolve())
    existing: list[str] = []
    if STAMP_FILE.is_file():
        try:
            for line in STAMP_FILE.read_text(encoding="utf-8").splitlines():
                if line.strip() and not line.startswith(resolved + "|"):
                    existing.append(line)
        except OSError:
            pass
    existing.append(entry)
    STAMP_FILE.write_text("\n".join(existing) + "\n", encoding="utf-8")


def has_valid_prototype_stamp(abs_html: Path) -> bool:
    entry = _stamp_entry_for(abs_html)
    if not entry or not STAMP_FILE.is_file():
        return False
    try:
        lines = STAMP_FILE.read_text(encoding="utf-8").splitlines()
    except OSError:
        return False
    return entry in lines


def _resolve_verify_prototype_script(root: Path) -> Path:
    candidate = root / "scripts/verify_prototype_html.sh"
    if candidate.is_file():
        return candidate
    return SCRIPT_REPO_ROOT / "scripts/verify_prototype_html.sh"


def run_verify_prototype_html(abs_html: Path, root: Path) -> tuple[bool, str]:
    script = _resolve_verify_prototype_script(root)
    if not script.is_file():
        return False, f"Missing verify_prototype_html.sh at {script}"
    try:
        proc = subprocess.run(
            ["bash", str(script), str(abs_html)],
            cwd="/tmp",
            capture_output=True,
            text=True,
            timeout=55,
        )
    except subprocess.TimeoutExpired:
        return False, "verify_prototype_html.sh timed out after 55s"
    combined = (proc.stdout or "") + ("\n" + proc.stderr if proc.stderr else "")
    if proc.returncode != 0 or "PROTOTYPE_FIDELITY_OK" not in (proc.stdout or ""):
        tail = "\n".join(combined.strip().splitlines()[-25:])
        return False, tail
    return True, "PROTOTYPE_FIDELITY_OK"


# MARK: - PreToolUse Reconstruction & Interception

def _reconstruct_post_edit(path_str: str, args: dict[str, Any]) -> tuple[str | None, bool]:
    """Returns (reconstructed_text, should_check). If target missing in edit_file, returns (None, False)."""
    if "Content" in args:
        new_part = str(args.get("Content", ""))
        if args.get("Append"):
            existing = Path(path_str).read_text(encoding="utf-8") if Path(path_str).is_file() else ""
            return existing + new_part, True
        return new_part, True
    if "content" in args:
        return str(args.get("content", "")), True

    if not Path(path_str).is_file():
        return None, False
    existing = Path(path_str).read_text(encoding="utf-8")

    if "Edits" in args and isinstance(args["Edits"], list):
        updated = existing
        for item in args["Edits"]:
            if not isinstance(item, dict):
                continue
            tgt = item.get("Target")
            rep = item.get("Replacement", "")
            if not isinstance(tgt, str) or tgt not in updated:
                return None, False
            updated = updated.replace(tgt, str(rep))
        return updated, True

    if "edits" in args and isinstance(args["edits"], list):
        updated = existing
        for item in args["edits"]:
            if not isinstance(item, dict):
                continue
            tgt = item.get("old_string")
            rep = item.get("new_string", "")
            if not isinstance(tgt, str) or tgt not in updated:
                return None, False
            updated = updated.replace(tgt, str(rep))
        return updated, True

    if "Target" in args:
        tgt = str(args.get("Target", ""))
        rep = str(args.get("Replacement", ""))
        if tgt not in existing:
            return None, False
        return existing.replace(tgt, rep), True

    if "old_string" in args:
        tgt = str(args.get("old_string", ""))
        rep = str(args.get("new_string", ""))
        if tgt not in existing:
            return None, False
        return existing.replace(tgt, rep), True

    if "ReplacementChunks" in args and isinstance(args["ReplacementChunks"], list):
        updated = existing
        for chunk in args["ReplacementChunks"]:
            if not isinstance(chunk, dict):
                continue
            tgt = chunk.get("TargetContent")
            rep = chunk.get("ReplacementContent", "")
            if not isinstance(tgt, str) or tgt not in updated:
                return None, False
            updated = updated.replace(tgt, str(rep))
        return updated, True

    return None, False


def check_pre_tool_use(tool_name: str, args: dict[str, Any], root: Path, cwd_str: str) -> str | None:
    """Returns a non-empty denial reason if the tool call violates Kooro gates, or None if allowed."""
    t_low = tool_name.lower()

    # 1. File Write / Edit interception
    target_path = str(args.get("Path") or args.get("TargetFile") or args.get("file_path") or "").strip()
    is_write_or_edit = bool(target_path) and any(
        k in args for k in ("Content", "content", "Target", "old_string", "Edits", "edits", "ReplacementChunks")
    )
    if is_write_or_edit:
        p = Path(target_path)
        if not p.is_absolute() and cwd_str:
            p = Path(cwd_str) / p
        rel_path = to_rel_posix(p, root)
        reconstructed, should_check = _reconstruct_post_edit(str(p), args)
        if should_check and reconstructed is not None:
            violations = audit_file_content(rel_path, reconstructed, force_check=False)
            if violations:
                return (
                    f"KOORO HARD GATE BLOCKED EDIT to {rel_path}:\n"
                    + "\n".join(f"- {item}" for item in violations[:12])
                    + "\nFix every violation in your edit before writing."
                )

    # 2. HTML Render / Preview interception
    is_html_render = "html_render" in t_low
    is_html_preview = "html_preview" in t_low
    if not is_html_render and not is_html_preview:
        if "title" in args and "height" in args and ("path" in args or "html" in args):
            is_html_render = True
        elif "width" in args and ("path" in args or "html" in args) and "url" not in args:
            is_html_preview = True

    if is_html_render or is_html_preview:
        inline_html = args.get("html")
        if isinstance(inline_html, str) and inline_html.strip():
            return (
                'KOORO GATE G-16 BLOCKED inline HTML: write prototype to .private/<name>.html with '
                'data-kooro-prototype="v1" and pass `path`.'
            )
        raw_path = str(args.get("path") or "").strip()
        if raw_path:
            html_path = Path(raw_path)
            if not html_path.is_absolute():
                html_path = (Path(cwd_str) if cwd_str else root) / html_path
            if not html_path.is_file():
                return f"KOORO GATE G-16 BLOCKED: HTML file does not exist at {html_path}."
            try:
                html_text = html_path.read_text(encoding="utf-8")
            except Exception as exc:
                return f"KOORO GATE G-16 BLOCKED: failed to read {html_path}: {exc}"
            rel_html = to_rel_posix(html_path, root)
            html_violations = audit_file_content(rel_html, html_text, force_check=True)
            if html_violations:
                return (
                    f"KOORO GATE G-16 BLOCKED {tool_name} on {rel_html}:\n"
                    + "\n".join(f"- {item}" for item in html_violations[:12])
                )
            if (is_html_render or is_html_preview) and not has_valid_prototype_stamp(html_path):
                ok, detail = run_verify_prototype_html(html_path, root)
                if not ok:
                    return (
                        f"KOORO GATE G-16/G-23 BLOCKED {tool_name} — WKWebView 1:1 token/geometry/optical verification failed on {rel_html}:\n"
                        f"{detail}"
                    )

    # 3. Browser bypass prevention
    if "browser" in t_low and "url" in args:
        url = str(args.get("url") or "").strip()
        url_no_q = url.split("?")[0].split("#")[0].lower()
        if url_no_q.startswith("file://") or url_no_q.endswith(".html") or url_no_q.endswith(".htm"):
            return (
                "KOORO GATE BLOCKED browser on local HTML file:// URL; "
                "use verify_prototype_html.sh + html_preview + html_render for offline prototypes."
            )

    # 4. Run Command bypass & Mascot overwrite prevention
    if t_low in ("run_command", "bash") or "CommandLine" in args or "command" in args:
        cmd = str(args.get("CommandLine") or args.get("command") or "")
        if cmd:
            if re.search(r"\bgit\s+(?:commit|push)\b[^\n;|&]*(?:--no-verify|\s-n(?:\s|$))", cmd):
                return "KOORO HARD GATE BLOCKED git --no-verify/-n: pre-commit & pre-push verification gates cannot be bypassed."
            if re.search(r"(?:python[0-9.]*\s+-m\s+http\.server|busybox\s+httpd)", cmd):
                return "KOORO HARD GATE BLOCKED local HTTP server for prototype rendering; use verify_prototype_html.sh + html_render."
            if re.search(r"(?:^|[;&|\s])open\s+[^\n;|&]*\.html?(?:\s|$)", cmd):
                return "KOORO HARD GATE BLOCKED `open *.html`: use verify_prototype_html.sh + html_preview/html_render."
            if re.search(
                r"(?:(?:>|>>|\btee\b|\bsed\b[^\n]*-i|\bperl\b[^\n]*-i|\bcp\b|\bmv\b)[^\n;|&]*MascotRenderer\.swift"
                r"|\bpython[0-9.]*\b[^\n;|&]*MascotRenderer\.swift[^\n;|&]*write)",
                cmd,
            ):
                return "KOORO HARD GATE BLOCKED shell mutation targeting locked MascotRenderer.swift (Plan 0)."
            if not os.environ.get("CI") and not os.environ.get("GITHUB_ACTIONS") and "KOORO_ALLOW_GUI_FOCUS=1" not in cmd:
                if (
                    re.search(r"verify_kooro\.sh", cmd)
                    or re.search(r"--verify-uiux-gates", cmd)
                    or re.search(r"--verify-live-panel", cmd)
                    or re.search(r"build_kooro\.sh[^\n;|&]*--install", cmd)
                    or re.search(r"\bopen\s+(?!-g\b)[^\n;|&]*Kooro\.app", cmd)
                ):
                    return (
                        "KOORO GATE [AG-FOCUS-23] BLOCKED focus-stealing GUI command on user desktop; "
                        "use headless verify_prototype_html.sh or 'swift test -Xswiftc -warnings-as-errors' instead "
                        "(pass KOORO_ALLOW_GUI_FOCUS=1 only when user explicitly requests live GUI/install verification)."
                    )

    return None


def check_stop_gate(root: Path) -> list[str]:
    failures = audit_workspace(root)

    private_dir = root / ".private"
    if private_dir.is_dir():
        for dirpath, dirnames, filenames in os.walk(private_dir):
            dirnames[:] = sorted(d for d in dirnames if d not in EXEMPT_PATH_PARTS and not d.startswith("exp-r"))
            for fname in sorted(filenames):
                if not fname.lower().endswith((".html", ".htm")):
                    continue
                full = Path(dirpath) / fname
                if not has_valid_prototype_stamp(full):
                    ok, detail = run_verify_prototype_html(full, root)
                    if not ok:
                        rel = to_rel_posix(full, root)
                        failures.append(f"[AG-HTML-9] Active prototype {rel} failed verify_prototype_html.sh: {detail}")

    return failures


# MARK: - Hook Protocol Entrypoints

def handle_agy_hook() -> int:
    raw = sys.stdin.read().strip()
    if not raw:
        print("{}")
        return 0
    try:
        payload = json.loads(raw)
    except Exception:
        print("{}")
        return 0

    event = str(payload.get("hookEventName") or "")
    root = resolve_repo_root()
    cwd_str = str(payload.get("cwd") or root)

    if event == "SessionStart":
        if (root / ".githooks").is_dir():
            try:
                subprocess.run(
                    ["git", "-C", str(root), "config", "core.hooksPath", ".githooks"],
                    capture_output=True,
                    timeout=5,
                )
            except Exception:
                pass
        print("{}")
        return 0

    if event == "PreToolUse":
        tool_call = payload.get("toolCall") if isinstance(payload.get("toolCall"), dict) else {}
        tool_name = str(tool_call.get("name") or payload.get("toolName") or "")
        args = tool_call.get("args") if isinstance(tool_call.get("args"), dict) else {}
        reason = check_pre_tool_use(tool_name, args, root, cwd_str)
        if reason:
            print(json.dumps({"decision": "deny", "reason": reason}, ensure_ascii=False))
        else:
            print(json.dumps({"decision": "allow"}))
        return 0

    if event == "Stop":
        termination = str(payload.get("terminationReason") or "")
        exec_num = int(payload.get("executionNum", 0) or 0)
        if termination == "NO_TOOL_CALL" and exec_num <= 2:
            failures = check_stop_gate(root)
            if failures:
                reason = (
                    "KOORO HARD GATE FORCE-CORRECTION — You cannot finish this turn until all workspace & prototype "
                    "gate violations are fixed:\n"
                    + "\n".join(f"- {f}" for f in failures[:15])
                )
                print(json.dumps({"decision": "continue", "reason": reason}, ensure_ascii=False))
                return 0
        print(json.dumps({"decision": "allow"}))
        return 0

    print("{}")
    return 0


def handle_claude_hook() -> int:
    raw = sys.stdin.read().strip()
    if not raw:
        print("{}")
        return 0
    try:
        payload = json.loads(raw)
    except Exception:
        print("{}")
        return 0

    root = resolve_repo_root()
    cwd_str = str(payload.get("cwd") or root)
    event = str(payload.get("hook_event_name") or "")
    if not event:
        event = "PreToolUse" if "tool_name" in payload else ("Stop" if "stop_hook_active" in payload else "")

    if event == "PreToolUse":
        tool_name = str(payload.get("tool_name") or "")
        args = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
        reason = check_pre_tool_use(tool_name, args, root, cwd_str)
        if reason:
            sys.stderr.write(reason + "\n")
            return 2
        print("{}")
        return 0

    if event == "Stop":
        if not payload.get("stop_hook_active", False):
            failures = check_stop_gate(root)
            if failures:
                reason = (
                    "KOORO HARD GATE FORCE-CORRECTION — Fix all workspace & prototype violations before finishing:\n"
                    + "\n".join(f"- {f}" for f in failures[:15])
                )
                print(json.dumps({"decision": "block", "reason": reason}, ensure_ascii=False))
                return 0
        print("{}")
        return 0

    print("{}")
    return 0


def handle_git_pre_commit() -> int:
    root = resolve_repo_root()
    failures: list[str] = []

    try:
        proc = subprocess.run(
            ["git", "-C", str(root), "diff", "--cached", "--name-only", "--diff-filter=ACMR"],
            capture_output=True,
            text=True,
            timeout=10,
        )
        if proc.returncode == 0:
            for rel in proc.stdout.splitlines():
                rel = rel.strip()
                if not rel:
                    continue
                p = root / rel
                if p.is_file() and p.suffix.lower() in (".swift", ".html", ".htm", ".md", ".sh", ".yml"):
                    failures.extend(audit_file_content(rel, p.read_text(encoding="utf-8"), force_check=False))
    except Exception:
        pass

    failures.extend(audit_workspace(root))
    deduped = list(dict.fromkeys(failures))
    if deduped:
        sys.stderr.write("KOORO GIT PRE-COMMIT GATE FAILED:\n")
        for f in deduped:
            sys.stderr.write(f"  - {f}\n")
        return 1

    print("KOORO_PRE_COMMIT_OK")
    return 0


# MARK: - Self-Test (Backtesting AgentGuard Interception Rules)

def _run_hook_subprocess(args: list[str], payload: dict[str, Any], env_root: Path) -> subprocess.CompletedProcess[str]:
    env = dict(os.environ)
    env.pop("CI", None)
    env.pop("GITHUB_ACTIONS", None)
    env["KOORO_GUARD_ROOT"] = str(env_root)
    return subprocess.run(
        [sys.executable, str(Path(__file__).resolve()), *args],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        env=env,
        timeout=30,
    )


def run_self_test() -> int:
    root = SCRIPT_REPO_ROOT

    with tempfile.TemporaryDirectory(prefix="kooro-guard-selftest-") as tmp:
        tmp_root = Path(tmp)
        (tmp_root / "Sources/Capi/Views/Mascot").mkdir(parents=True)
        (tmp_root / "Sources/Capi/Views/Launcher").mkdir(parents=True)
        (tmp_root / "Sources/Capi/Views/Assistant").mkdir(parents=True)
        (tmp_root / "Sources/Capi/State").mkdir(parents=True)
        (tmp_root / "Sources/Capi/App").mkdir(parents=True)
        (tmp_root / "Sources/CapiCore/Settings").mkdir(parents=True)
        (tmp_root / ".private").mkdir(parents=True)

        # Seed a real file for edit_file tests
        launcher_panel_path = tmp_root / "Sources/Capi/App/LauncherPanel.swift"
        launcher_panel_path.write_text("final class LauncherPanel { func setup() { self.hasShadow = false } }\n", encoding="utf-8")

        mascot_path = tmp_root / "Sources/Capi/Views/Mascot/MascotRenderer.swift"
        mascot_path.write_text((root / "Sources/Capi/Views/Mascot/MascotRenderer.swift").read_text(encoding="utf-8"), encoding="utf-8")

        search_well_path = tmp_root / "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift"
        search_well_path.write_text(
            "struct LauncherSearchWellView: View { var body: some View { EmptyView() } }\n",
            encoding="utf-8",
        )

        # 1. Edit deny: mutating MascotRenderer palette/mouth
        bad_mascot = mascot_path.read_text(encoding="utf-8").replace("0xECEAE3", "0xFFFFFF") + "\nlet mouthPath = 1\n"
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(mascot_path), "Content": bad_mascot}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"1 failed: {r.stdout}"

        # 2. Edit deny: Capibara naming in Sources/
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/State/Foo.swift"), "Content": 'let app = "Capibara"'}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"2 failed: {r.stdout}"

        # 3. Edit deny: ⌥Space hijacking ⌘⌘ in AGENTS.md / HotkeyBinding.swift
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "AGENTS.md"), "Content": "Trigger with Option+Space"}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"3a failed: {r.stdout}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/CapiCore/Settings/HotkeyBinding.swift"), "Content": "static let defaultLauncher: HotkeyBinding = .option"}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"3b failed: {r.stdout}"

        # 4. Edit deny: AI slop pills in MenuBarCockpitView
        cockpit_slop = 'struct MenuBarCockpitView: View { var body: some View { compactTag("本地记忆") } }'
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift"), "Content": cockpit_slop}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"4 failed: {r.stdout}"

        # 5. Edit deny: Mouse-only Button lacking .capiKeyboardBinding + back chevron.left
        bad_btn_sw = 'struct S: View { var body: some View { Button("Go") { } } }'
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift"), "Content": bad_btn_sw}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"5a failed: {r.stdout}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "edit_file", "args": {"Path": str(search_well_path), "Target": "EmptyView()", "Replacement": 'Button("Back") { Image(systemName: "chevron.left") }.capiKeyboardBinding("Esc")'}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"5b failed: {r.stdout}"

        # 6. Edit deny: hasShadow = true in LauncherPanel.swift
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "edit_file", "args": {"Path": str(launcher_panel_path), "Target": "self.hasShadow = false", "Replacement": "self.hasShadow = true"}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"6 failed: {r.stdout}"

        # 7. Edit deny: raw .spring( in Views/
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/ClipboardHistoryView.swift"), "Content": 'struct C: View { var body: some View { Text("a").animation(.spring(response: 0.2), value: 1) } }' }}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"7 failed: {r.stdout}"

        # 8. Edit deny: Hand-rolled #050608 notch-drawer HTML & .kb-deck HTML
        bad_html = tmp_root / ".private/bad-flow.html"
        bad_html_src = '<html><body><div class="notch-island" style="border: 1px solid #fff; background:#050608;"><div class="nd-check">⌥Space</div></div><div class="kb-deck"></div></body></html>'
        bad_html.write_text(bad_html_src, encoding="utf-8")
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(bad_html), "Content": bad_html_src}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"8 failed: {r.stdout}"

        # 9. html_render deny: inline HTML and unaligned/drifted file path
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "mcp_capibara_html_render", "args": {"title": "Bad", "height": 500, "html": "<div>hi</div>"}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"9a failed: {r.stdout}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "mcp_capibara_html_render", "args": {"title": "Bad", "height": 500, "path": str(bad_html)}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"9b failed: {r.stdout}"

        # 10. run_command deny: git commit --no-verify, http.server, open *.html, Mascot overwrite; allow normal git log
        for bad_cmd in (
            "git commit -m test --no-verify",
            "python3 -m http.server 8000",
            "open .private/bad-flow.html",
            "cat foo > Sources/Capi/Views/Mascot/MascotRenderer.swift",
        ):
            r = _run_hook_subprocess(
                ["--agy-hook"],
                {"hookEventName": "PreToolUse", "toolCall": {"name": "run_command", "args": {"CommandLine": bad_cmd}}},
                tmp_root,
            )
            assert json.loads(r.stdout)["decision"] == "deny", f"10 failed for {bad_cmd}: {r.stdout}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "run_command", "args": {"CommandLine": "git log -n 10 --oneline"}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "allow", f"10b falsely blocked git log: {r.stdout}"

        # 11. browser deny on file:// URL
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "mcp_capibara_browser", "args": {"action": "open", "url": "file:///tmp/test.html"}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "deny", f"11 failed: {r.stdout}"

        # 12. Stop hook forces continuation ("continue") when temp workspace has violations, then allows at executionNum=3
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "Stop", "terminationReason": "NO_TOOL_CALL", "executionNum": 0},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "continue", f"12a failed: {r.stdout}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "Stop", "terminationReason": "NO_TOOL_CALL", "executionNum": 3},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "allow", f"12b failed: {r.stdout}"

        # 13. Claude Code PreToolUse returns exit code 2 on violation and Stop returns decision=block
        r = _run_hook_subprocess(
            ["--claude-hook"],
            {"hook_event_name": "PreToolUse", "tool_name": "Write", "tool_input": {"file_path": str(mascot_path), "content": bad_mascot}},
            tmp_root,
        )
        assert r.returncode == 2, f"13a expected exit 2, got {r.returncode}"

        r = _run_hook_subprocess(
            ["--claude-hook"],
            {"hook_event_name": "Stop", "stop_hook_active": False},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "block", f"13b failed: {r.stdout}"

        # 14. Clean repo file allowance check
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "edit_file", "args": {"Path": str(launcher_panel_path), "Target": "func setup()", "Replacement": "func configure()"}}},
            tmp_root,
        )
        assert json.loads(r.stdout)["decision"] == "allow", f"14 failed: {r.stdout}"

        # 15. Backtest Gate G-18: Duplicate Cockpit loading & misaligned composer/search inputs blocked at PreToolUse
        bad_cockpit_load = """
        struct MenuBarCockpitView: View {
            var body: some View {
                VStack(spacing: 0) {
                    if !resolvedActiveWorkers.isEmpty { ForEach(resolvedActiveWorkers) { _ in EmptyView() } }
                    Text("正在 Auto 权限下读取记忆并执行推理…")
                    HStack(alignment: .bottom, spacing: 8) { EmptyView() }
                }
            }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift"), "Content": bad_cockpit_load}}},
            tmp_root,
        )
        out15a = json.loads(r.stdout)
        assert out15a["decision"] == "deny" and "AG-LOAD-10" in out15a["reason"] and "AG-ALIGN-11" in out15a["reason"], f"15a failed: {out15a}"

        bad_phantom_wrapper = """
        struct SampleComposerView: View {
            var showChip: Bool = false
            var body: some View {
                VStack(alignment: .leading, spacing: 6) {
                    VStack(spacing: 0) {
                        if showChip {
                            Text("chip")
                        }
                    }
                    HStack(alignment: .center) { Text("input") }
                }
            }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/SampleComposerView.swift"), "Content": bad_phantom_wrapper}}},
            tmp_root,
        )
        out15b = json.loads(r.stdout)
        assert out15b["decision"] == "deny" and "AG-ALIGN-11" in out15b["reason"], f"15b failed: {out15b}"

        bad_composer = "final class CapiComposerTextView { func applyUniformTypingAttributes() {} }"
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/ExpandingComposerField.swift"), "Content": bad_composer}}},
            tmp_root,
        )
        out15c = json.loads(r.stdout)
        assert out15c["decision"] == "deny" and "AG-ALIGN-11" in out15c["reason"], f"15c failed: {out15c}"

        bad_search = "final class CapiNativeTextField: NSTextField {}"
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/SearchTextField.swift"), "Content": bad_search}}},
            tmp_root,
        )
        out15d = json.loads(r.stdout)
        assert out15d["decision"] == "deny" and "AG-ALIGN-11" in out15d["reason"], f"15d failed: {out15d}"

        # 16. Backtest Gate G-16.A..E: Olive glass drift, Unicode icon stand-ins, shrunk 30px mascot, missing rim, missing 追问… clear
        bad_proto_drift = """<!doctype html><html data-kooro-prototype="v1"><head><style>
        :root {
          --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
          --capi-radius-shell: 22px; --capi-radius-inner: 14px;
          --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
          --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
        }
        .kooro-launcher { width: 560px; background: rgba(40, 44, 42, 0.84); backdrop-filter: blur(28px); }
        .kooro-mascot-img { width: 30px; height: 30px; }
        </style></head><body>
        <div class="kooro-launcher"><img class="kooro-mascot-img" src="mascot_resting.png"><div class="kooro-search-input"></div>
        <div class="kooro-clipboard-pill">剪贴板 ⇧⌘V</div><div class="kooro-agent-row2">快答 ⚡ 后台 Claude ⌄</div>
        <div class="k-user-bubble"></div><div class="k-agent-turn"><div class="k-agent-answer"></div></div><div class="k-followup-composer"></div>
        <div class="kooro-stage-footer">⌘⌘ Esc ⌘K</div><div id="keystrokeProOverlay"></div></div>
        <script>window.__KOORO_FLOW__={phases:["summon","input","process","result"]}; const s={expectsProcessStage:true};</script></body></html>"""
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / ".private/drifted-flow.html"), "Content": bad_proto_drift}}},
            tmp_root,
        )
        out16 = json.loads(r.stdout)
        reason16 = out16["reason"]
        assert out16["decision"] == "deny" and "rgba(40, 44, 42" in reason16 and "AG-HTML-10" in reason16 and "追问…" in reason16, f"16 failed: {out16}"

        # 17. Backtest Gate G-19 & G-16.F..I: AG-MOTION-12 & AG-HTML-11 block resize/delete flash & fake-scale static HTML
        bad_panel_root = """
        struct CapiPanelRootView: View {
            var body: some View {
                VStack { EmptyView() }
                    .frame(width: scaledCardWidth, height: scaledCardHeight)
                    .animation(CapiMotion.layout(reduceMotion: false), value: model.desiredPanelHeight)
            }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/CapiPanelRootView.swift"), "Content": bad_panel_root}}},
            tmp_root,
        )
        out17a = json.loads(r.stdout)
        assert out17a["decision"] == "deny" and "AG-MOTION-12" in out17a["reason"], f"17a failed: {out17a}"

        bad_scaled_html = """<!doctype html><html data-kooro-prototype="v1"><head><style>
        :root {
          --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
          --capi-radius-shell: 22px; --capi-radius-inner: 14px;
          --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
          --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
        }
        .kooro-launcher { width: 560px; background: rgba(16, 20, 28, 0.58); border: 1px solid rgba(255,255,255,0.18); backdrop-filter: blur(28px); transform: translateX(-50%) scale(0.97); }
        .kooro-mascot-img { width: 36px; height: 36px; }
        </style></head><body><svg><filter id="l"><feDisplacementMap/></filter></svg>
        <div class="kooro-launcher"><img class="kooro-mascot-img" src="mascot_resting.png"><div class="kooro-search-input"></div>
        <div class="kooro-clipboard-pill">剪贴板 ⇧⌘V</div><div class="kooro-agent-row2">快答 后台 追问…</div>
        <div class="k-user-bubble"></div><div class="k-agent-turn"><div class="k-grok-loader"><span class="k-grok-node"></span></div><div class="k-agent-answer"></div></div><div class="k-followup-composer"></div>
        <div class="kooro-stage-footer">⌘⌘ Esc ⌘K</div><div id="keystrokeProOverlay"></div></div>
        <script>window.__KOORO_FLOW__={phases:["summon","input","process","result"]}; const s={expectsProcessStage:true};</script></body></html>"""
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / ".private/scaled-no-stream.html"), "Content": bad_scaled_html}}},
            tmp_root,
        )
        out17b = json.loads(r.stdout)
        assert out17b["decision"] == "deny" and "AG-HTML-11" in out17b["reason"], f"17b failed: {out17b}"

        # 18. Backtest Gate G-16.J: AG-HTML-12 blocks rushed playback (<9500ms) & missing scene curtain / speed controls
        bad_rushed_html = """<!doctype html><html data-kooro-prototype="v1"><head><style>
        :root {
          --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
          --capi-radius-shell: 22px; --capi-radius-inner: 14px;
          --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
          --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
        }
        .kooro-launcher { width: 560px; background: rgba(16, 20, 28, 0.58); border: 1px solid rgba(255,255,255,0.18); backdrop-filter: blur(28px); }
        .kooro-mascot-img { width: 36px; height: 36px; }
        </style></head><body><canvas class="kooro-liquid-glass-canvas"></canvas>
        <div class="kooro-launcher"><img class="kooro-mascot-img" src="mascot_resting.png"><canvas class="kooro-mascot-canvas"></canvas>
        <div class="kooro-search-input"></div><div class="kooro-clipboard-pill">剪贴板 ⇧⌘V</div>
        <div class="kooro-agent-row2">快答 后台</div><div>未找到匹配应用</div><div>剪贴板历史</div>
        <div class="k-user-bubble"></div><div class="k-agent-turn"><div class="k-grok-loader"><span class="k-grok-node"></span></div><div class="k-agent-answer"></div><span class="k-stream-caret"></span></div>
        <div class="k-followup-composer">追问…</div><div class="kooro-stage-footer">⌘⌘ Esc ⌘K</div><div id="keystrokeProOverlay"></div></div>
        <script>
          /* GLSL stubs: refract( sdSuperellipse etaR etaG etaB fresnel __KOORO_GLASS_DIAG__ superPoint rgba(28, 30, 28, 0.22) */
          window.__KOORO_FLOW__={getSpec:()=>({scenarios:[{durationMs:6800,expectsProcessStage:true,phases:["summon","input","process","result"]}]})};
        </script></body></html>"""
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / ".private/rushed-flow.html"), "Content": bad_rushed_html}}},
            tmp_root,
        )
        out18 = json.loads(r.stdout)
        assert out18["decision"] == "deny" and "AG-HTML-12" in out18["reason"], f"18 failed: {out18}"

        # 19. Backtest Gate G-20 / G-16.K: AG-SLOP-3 & AG-HTML-13 block self-explanatory meta-UI & pitch decks
        bad_swift_meta = """
        struct LauncherFastStageView: View {
            var body: some View {
                VStack {
                    Text("正在流式生成")
                    Text("正在思考…")
                }
            }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift"), "Content": bad_swift_meta}}},
            tmp_root,
        )
        out19a = json.loads(r.stdout)
        assert out19a["decision"] == "deny" and "AG-SLOP-3" in out19a["reason"] and "正在流式生成" in out19a["reason"], f"19a failed: {out19a}"

        bad_html_meta = bad_rushed_html.replace("</body>", '<div class="logic-grid"><div class="logic-card">正在流式生成 · 命中 2 条本地记录</div></div></body>')
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / ".private/meta-slop.html"), "Content": bad_html_meta}}},
            tmp_root,
        )
        out19b = json.loads(r.stdout)
        assert out19b["decision"] == "deny" and "AG-HTML-13" in out19b["reason"], f"19b failed: {out19b}"

        # 20. Backtest Gate G-21: AG-LIQ-21 & AG-HTML-14 block frozen loading mascot, missing GlassEffectContainer, opaque slab & missing Grok loader
        bad_theme_no_morph = """
        struct LauncherPanelSurfaceModifier: ViewModifier {
            func body(content: Content) -> some View {
                content.glassEffect(.regular, in: .rect(cornerRadius: 22))
            }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Theme/LauncherSurfaceTheme.swift"), "Content": bad_theme_no_morph}}},
            tmp_root,
        )
        out20a_theme = json.loads(r.stdout)
        assert out20a_theme["decision"] == "deny" and "AG-LIQ-21" in out20a_theme["reason"], f"20a theme failed: {out20a_theme}"

        bad_frozen_mascot = """
        final class MascotController {
            func stepFrame(now: TimeInterval) {
                let hasActiveTimeline = (behaviorContext.stage == .running)
                if !hasActiveTimeline {}
            }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/Mascot/MascotController.swift"), "Content": bad_frozen_mascot}}},
            tmp_root,
        )
        out20a_mascot = json.loads(r.stdout)
        assert out20a_mascot["decision"] == "deny" and "AG-LIQ-21" in out20a_mascot["reason"], f"20a mascot failed: {out20a_mascot}"

        bad_opaque_html = bad_rushed_html.replace("0.58", "0.90").replace("durationMs:6800", "durationMs:12000").replace(
            '<div class="k-grok-loader"><span class="k-grok-node"></span></div>', ""
        ).replace('<canvas class="kooro-liquid-glass-canvas"></canvas>', "")
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / ".private/opaque-nolens.html"), "Content": bad_opaque_html}}},
            tmp_root,
        )
        out20b = json.loads(r.stdout)
        assert out20b["decision"] == "deny" and "AG-HTML-14" in out20b["reason"], f"20b failed: {out20b}"

        # 21. Backtest Gate G-22: AG-LIQ-22 & AG-HTML-15 block blue mascot halo, crushed squint, broken url(#) backdrop-filter, feTurbulence, purple wash & fake mascot
        bad_avatar_halo = """
        private struct FastStageMascotAvatarView: View {
            var body: some View {
                ZStack {
                    Circle().fill(.blue)
                    TitaniumMascotView(size: 36, radius: 12.8, rig: mascot.rig)
                }
            }
        }
        private struct FastGrokLoadingPulseView: View { var body: some View { EmptyView() } }
        private struct FastThreadIntrinsicHeightKey: PreferenceKey { static let defaultValue: CGFloat = 0 }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift"), "Content": bad_avatar_halo}}},
            tmp_root,
        )
        out21a = json.loads(r.stdout)
        assert out21a["decision"] == "deny" and "AG-LIQ-22" in out21a["reason"], f"21a avatar failed: {out21a}"

        bad_crushed_squint = """
        final class MascotController {
            func stepFrame(now: TimeInterval) {
                switch behaviorContext.stage {
                case .fastLoading:
                    targetSquint = 0.54
                case .fastSettled:
                    targetSquint = 0.0
                }
                let hasActiveTimeline = (behaviorContext.stage == .running || behaviorContext.stage == .fastLoading)
                if !hasActiveTimeline {}
            }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/Views/Mascot/MascotController.swift"), "Content": bad_crushed_squint}}},
            tmp_root,
        )
        out21b = json.loads(r.stdout)
        assert out21b["decision"] == "deny" and "AG-LIQ-22" in out21b["reason"], f"21b squint failed: {out21b}"

        bad_fake_lens_html = bad_rushed_html.replace("durationMs:6800", "durationMs:12000").replace(
            "/* GLSL stubs:",
            ".kooro-launcher { backdrop-filter: url(#kooroLiquidGlassLens) blur(26px); background: #7B61FF; } .k-mascot-halo {} /*",
        ).replace(
            "<canvas class=\"kooro-liquid-glass-canvas\"></canvas>",
            "<svg><filter id=\"kooroLiquidGlassLens\"><feTurbulence/></filter></svg>",
        )
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / ".private/fake-lens-purple.html"), "Content": bad_fake_lens_html}}},
            tmp_root,
        )
        out21c = json.loads(r.stdout)
        assert out21c["decision"] == "deny" and "AG-HTML-15" in out21c["reason"] and "AG-HTML-14" in out21c["reason"], f"21c html failed: {out21c}"

        # 22. Backtest 20: Block focus-stealing live GUI commands without KOORO_ALLOW_GUI_FOCUS=1 & enforce open -g in build_kooro.sh
        for focus_cmd in (
            "bash ./scripts/verify_kooro.sh",
            "/tmp/kooro-build-stage/Kooro.app/Contents/MacOS/Kooro --verify-uiux-gates",
            "/tmp/kooro-build-stage/Kooro.app/Contents/MacOS/Kooro --verify-live-panel /tmp/out",
            "bash ./scripts/build_kooro.sh release --install",
            "open /Applications/Kooro.app",
        ):
            r = _run_hook_subprocess(
                ["--agy-hook"],
                {"hookEventName": "PreToolUse", "toolCall": {"name": "run_command", "args": {"CommandLine": focus_cmd}}},
                tmp_root,
            )
            out22 = json.loads(r.stdout)
            assert out22["decision"] == "deny" and "AG-FOCUS-23" in out22["reason"], f"22 focus deny failed for {focus_cmd}: {out22}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "run_command", "args": {"CommandLine": "KOORO_ALLOW_GUI_FOCUS=1 bash ./scripts/verify_kooro.sh"}}},
            tmp_root,
        )
        out22_allow = json.loads(r.stdout)
        assert out22_allow["decision"] == "allow", f"22 explicit GUI override failed: {out22_allow}"

        bad_build_script = (root / "scripts/build_kooro.sh").read_text(encoding="utf-8").replace("open -g /Applications/Kooro.app", "open /Applications/Kooro.app")
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "scripts/build_kooro.sh"), "Content": bad_build_script}}},
            tmp_root,
        )
        out22_script = json.loads(r.stdout)
        assert out22_script["decision"] == "deny" and "AG-FOCUS-23" in out22_script["reason"], f"22 build_kooro audit failed: {out22_script}"

        # 23. Backtest 21: AG-HTML-16 blocks metric-gamed HTML (missing .k-route-track/<kbd>/.k-turn-sparkle, blue route pill, raw slider, ⌥↵ footer) on write_file & html_preview
        gamed_html = (
            bad_rushed_html.replace("durationMs:6800", "durationMs:12000")
            .replace("</style>", ".k-route-opt.active { background: #007AFF; }\n#keystrokeProOverlay{}\n</style>")
            .replace("<body>", '<body><div id="sceneCurtainBanner"></div><button id="loopModeBtn"></button><button class="k-speed-btn"></button><button class="k-speed-btn"></button><input type="range" id="scrubber">', 1)
            .replace("⌘⌘ Esc ⌘K", "⌥↵ 转后台 · Esc 返回 · ⌘K 更多")
        )
        gamed_path = tmp_root / ".private/gamed-metric.html"
        gamed_path.write_text(gamed_html, encoding="utf-8")
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(gamed_path), "Content": gamed_html}}},
            tmp_root,
        )
        out23_write = json.loads(r.stdout)
        assert out23_write["decision"] == "deny" and "AG-HTML-16" in out23_write["reason"], f"23 write deny failed: {out23_write}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "mcp_capibara_html_preview", "args": {"path": str(gamed_path), "width": 740}}},
            tmp_root,
        )
        out23_preview = json.loads(r.stdout)
        assert out23_preview["decision"] == "deny" and "AG-HTML-16" in out23_preview["reason"], f"23 html_preview deny failed: {out23_preview}"

        # 24. Backtest 22: AG-APP-24 blocks reverting live app discovery in CapiAppModel.swift or naive bundleID-only drop in AppScanner.swift
        (tmp_root / "Sources/CapiCore/Apps").mkdir(parents=True)
        bad_scanner = "struct AppScanner { func scan() { let dedupKey = item.bundleIdentifier?.lowercased() ?? resolvedPath.lowercased() } }"
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/CapiCore/Apps/AppScanner.swift"), "Content": bad_scanner}}},
            tmp_root,
        )
        out24a = json.loads(r.stdout)
        assert out24a["decision"] == "deny" and "AG-APP-24" in out24a["reason"], f"24a AppScanner deny failed: {out24a}"

        bad_model_static_scan = """
        final class CapiAppModel {
            func scanApplications() { allLauncherItems = appScanner.scan() }
        }
        """
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/State/CapiAppModel.swift"), "Content": bad_model_static_scan}}},
            tmp_root,
        )
        out24b = json.loads(r.stdout)
        assert out24b["decision"] == "deny" and "AG-APP-24" in out24b["reason"], f"24b CapiAppModel deny failed: {out24b}"

        # 25. Backtest 23: AG-HTML-17 blocks double CSS+WebGL glass layer, missing .k-empty-card / ResizeObserver, & controls-before-stage
        double_layer_html = (
            gamed_html.replace('background: #007AFF', 'background: rgba(255,255,255,0.16)')
            .replace("⌘." , "⌘.")
            .replace("⌥↵ 转后台 · Esc 返回 · ⌘K 更多", "⌘↵ 转后台 · <kbd>Esc</kbd> 返回 · <kbd>⌘K</kbd> 更多")
            .replace("</body>", '<div class="proto-controls"></div><div class="proto-stage"></div><div class="k-route-track"></div><span class="k-turn-sparkle"></span><canvas class="kooro-liquid-glass-canvas"></canvas></body>')
        )
        double_path = tmp_root / ".private/double-layer-bad.html"
        double_path.write_text(double_layer_html, encoding="utf-8")
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(double_path), "Content": double_layer_html}}},
            tmp_root,
        )
        out25_write = json.loads(r.stdout)
        assert out25_write["decision"] == "deny" and "AG-HTML-17" in out25_write["reason"], f"25 write deny failed: {out25_write}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "mcp_capibara_html_preview", "args": {"path": str(double_path), "width": 740}}},
            tmp_root,
        )
        out25_preview = json.loads(r.stdout)
        assert out25_preview["decision"] == "deny" and "AG-HTML-17" in out25_preview["reason"], f"25 html_preview deny failed: {out25_preview}"

        # 26. Backtest 24: AG-HTML-18 blocks quarter-res >> 2 over-blur FBOs, < 0.75 chroma desaturation, & >= 0.50 opaque obsidianTint paint
        overblur_html = (
            double_layer_html.replace('<div class="proto-controls"></div><div class="proto-stage"></div>', '<div class="proto-stage"></div><div class="proto-controls"></div><div class="k-empty-card"></div>')
            .replace("background: rgba(18, 22, 26, 0.50);", "background: transparent;")
            + "<script>const qW = targetW >> 2; /* ResizeObserver */ const balancedEnv = mix(vec3(lumaVal), lensRGB, 0.42); const glassRGB = mix(balancedEnv, obsidianTint, 0.56);</script>"
        )
        overblur_path = tmp_root / ".private/overblur-bad.html"
        overblur_path.write_text(overblur_html, encoding="utf-8")
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(overblur_path), "Content": overblur_html}}},
            tmp_root,
        )
        out26_write = json.loads(r.stdout)
        assert out26_write["decision"] == "deny" and "AG-HTML-18" in out26_write["reason"], f"26 write deny failed: {out26_write}"

        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "mcp_capibara_html_preview", "args": {"path": str(overblur_path), "width": 740}}},
            tmp_root,
        )
        out26_preview = json.loads(r.stdout)
        assert out26_preview["decision"] == "deny" and "AG-HTML-18" in out26_preview["reason"], f"26 html_preview deny failed: {out26_preview}"

        # 27. Backtest 25: AG-PERM-25 blocks lossy permission-bypass fallbacks (Carbon RegisterEventHotKey in WindowSwitcherEventTap) & missing permission prompts in WindowSwitcherController
        bad_tap = "import Carbon.HIToolbox\nfinal class WindowSwitcherEventTap { func installCarbonFallback() { RegisterEventHotKey(50, 0, EventHotKeyID(), nil, 0, nil) } }"
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/System/WindowSwitcherEventTap.swift"), "Content": bad_tap}}},
            tmp_root,
        )
        out27a = json.loads(r.stdout)
        assert out27a["decision"] == "deny" and "AG-PERM-25" in out27a["reason"], f"27a WindowSwitcherEventTap deny failed: {out27a}"

        bad_ctrl = "final class WindowSwitcherController { func configure() { _ = eventTap.start() } }"
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/System/WindowSwitcherController.swift"), "Content": bad_ctrl}}},
            tmp_root,
        )
        out27b = json.loads(r.stdout)
        assert out27b["decision"] == "deny" and "AG-PERM-25" in out27b["reason"], f"27b WindowSwitcherController deny failed: {out27b}"

        # 28. Backtest 26: AG-PERM-26 blocks gating SCShareableContent capture on stale hasTCCEntry() (which loops macOS Screen Recording prompts)
        bad_sc_svc = "func prewarmWindows() { guard WindowScreenRecordingAccess.isGranted() || WindowScreenRecordingAccess.hasTCCEntry() else { return } }"
        r = _run_hook_subprocess(
            ["--agy-hook"],
            {"hookEventName": "PreToolUse", "toolCall": {"name": "write_file", "args": {"Path": str(tmp_root / "Sources/Capi/System/WindowSwitcherService.swift"), "Content": bad_sc_svc}}},
            tmp_root,
        )
        out28 = json.loads(r.stdout)
        assert out28["decision"] == "deny" and "AG-PERM-26" in out28["reason"], f"28 WindowSwitcherService stale TCC gate deny failed: {out28}"

    print("AGENT_GUARD_SELFTEST_OK")
    return 0


def main() -> int:
    args = sys.argv[1:]
    if args == ["--agy-hook"]:
        return handle_agy_hook()
    if args == ["--claude-hook"]:
        return handle_claude_hook()
    if args == ["--git-pre-commit"]:
        return handle_git_pre_commit()
    if args == ["--self-test"]:
        return run_self_test()
    if args == ["--audit-workspace"]:
        root = resolve_repo_root()
        failures = audit_workspace(root)
        if failures:
            sys.stderr.write("AGENT_GUARD_WORKSPACE_FAILED:\n")
            for f in failures:
                sys.stderr.write(f"  - {f}\n")
            return 1
        print("AGENT_GUARD_WORKSPACE_OK")
        return 0
    if len(args) == 2 and args[0] == "--check-file":
        root = resolve_repo_root()
        target = Path(args[1]).resolve()
        if not target.is_file():
            sys.stderr.write(f"AGENT_GUARD_FILE_NOT_FOUND: {target}\n")
            return 1
        rel = to_rel_posix(target, root)
        failures = audit_file_content(rel, target.read_text(encoding="utf-8"), force_check=True)
        if failures:
            sys.stderr.write(f"AGENT_GUARD_CHECK_FAILED ({rel}):\n")
            for f in failures:
                sys.stderr.write(f"  - {f}\n")
            return 1
        print(f"AGENT_GUARD_CHECK_OK: {rel}")
        return 0

    sys.stderr.write(
        "Usage: agent_guard.py [--agy-hook | --claude-hook | --git-pre-commit | --audit-workspace | --check-file <path> | --self-test]\n"
    )
    return 2


if __name__ == "__main__":
    sys.exit(main())
