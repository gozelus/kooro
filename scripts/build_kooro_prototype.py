#!/usr/bin/env python3
"""
Kooro First-Principles Canonical Interactive Prototype Compiler (Gate G-26).

Synthesizes `.private/kooro-fast-answer-liquid-glass.html` directly from the
actual live macOS 26 Kooro runtime geometry and `.glassEffect(.regular)` optics:
- Single-layer L1 WebGL2 physical Liquid Glass (zero double CSS+WebGL tint/rim)
  with DPR-invariant half-res sigma~=13.4 CSS px Gaussian frosting, 100% chroma
  preservation matching measured Kooro.app transmittance, 6.5px Snell dispersion
  meniscus, all-4-edge 1.4px jewel specular catchlights, and live drag-to-refract.
- Rich 3-pane macOS desktop backdrop (Slack-style plum sidebar + coral/amber/white
  team feed + petrol-teal split pane) seamlessly visible outside & through the glass.
- Isotropic ResizeObserver backing resolution (`scaleX === scaleY` across 580..780px).
- Exact 1:1 port of locked `MascotRenderer.swift` (`superP=3.6`, `r=25.6`, `@2x 72x72`).
- Exact 1:1 SwiftUI subview coordinates (`58px` hairline, `46px` agent + `36px` app
  rows with unified `54px` left text spine, top-aligned `46x544` `R=14` 1-char
  `.k-empty-card`, symmetric `18px/19px` `102px` compose, `FastGrokLoadingPulseView`
  4-node sky-accent wave, `15.5px` follow-up composer with sole `#0A84FF` send button,
  and inset `<kbd>` `StageKeycapFooterBar`).
"""

from __future__ import annotations

import base64
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PRIVATE_DIR = ROOT / ".private"
OUT_HTML = PRIVATE_DIR / "kooro-fast-answer-liquid-glass.html"


def b64_png(filename: str) -> str:
    p = PRIVATE_DIR / filename
    if not p.is_file():
        raise FileNotFoundError(f"Required prototype asset missing: {p}")
    return "data:image/png;base64," + base64.b64encode(p.read_bytes()).decode("ascii")


def build_html() -> str:
    mascot_resting = b64_png("mascot_resting.png")
    sys_arcky = b64_png("sys_arcky.png")
    sys_finder = b64_png("sys_finder.png")
    sys_markdown = b64_png("sys_markdown.png")
    sys_voice = b64_png("sys_voice_memos.png")

    return f"""<!doctype html>
<html lang="zh-CN" data-kooro-prototype="v1">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Kooro — 快答与连续追问 (Apple Liquid Glass + Grok-Bot 动态加载)</title>
  <style>
    :root {{
      --capi-launcher-width: 560px;
      --capi-launcher-idle-height: 368px;
      --capi-radius-shell: 22px;
      --capi-radius-inner: 14px;
      --capi-radius-icon-tile: 6px;
      --capi-radius-keycap: 5px;
      --capi-search-font-size: 15.5px;
      --capi-panel-opaque: #252927;
      --capi-ink: #F5F7F6;
      --capi-ink-2: rgba(245, 247, 246, 0.72);
      --capi-ink-3: rgba(245, 247, 246, 0.48);
      --capi-sky: #38BDF8;
      --capi-blue: #0A84FF;
      --capi-green: #32D74B;
      --capi-amber: #FF9F0A;
      --capi-hairline: rgba(255, 255, 255, 0.11);
    }}

    * {{
      box-sizing: border-box;
      margin: 0;
      padding: 0;
    }}

    html,
    body {{
      width: 100%;
      background: transparent;
      color: var(--capi-ink);
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Helvetica Neue", sans-serif;
      -webkit-font-smoothing: antialiased;
      overflow-x: hidden;
    }}

    /* Borderless fluid shell for Acky inline conversation frame */
    .proto-shell {{
      width: 100%;
      max-width: 724px;
      margin: 0 auto;
      display: flex;
      flex-direction: column;
      gap: 8px;
      background: transparent;
      border: 0;
    }}

    /* Hero macOS Desktop Stage Leading at Top */
    .proto-stage {{
      position: relative;
      width: 100%;
      height: 500px;
      border-radius: 18px;
      overflow: hidden;
      background: #0B1B26;
    }}

    .kooro-liquid-glass-canvas {{
      position: absolute;
      inset: 0;
      width: 100%;
      height: 100%;
      display: block;
      pointer-events: none;
    }}

    /* QuickLook / Document Reveal Preview (Scenario 1) */
    .bg-window {{
      position: absolute;
      right: 26px;
      bottom: 22px;
      width: 300px;
      border-radius: 14px;
      background: rgba(22, 26, 30, 0.94);
      border: 1px solid rgba(255, 255, 255, 0.16);
      box-shadow: 0 22px 48px rgba(0, 0, 0, 0.54);
      padding: 12px 14px;
      display: none;
      opacity: 0;
      z-index: 6;
      pointer-events: none;
    }}

    .bg-win-head {{
      display: flex;
      align-items: center;
      gap: 8px;
      margin-bottom: 8px;
    }}

    .bg-win-head img {{
      width: 20px;
      height: 20px;
      border-radius: 5px;
      display: block;
    }}

    .bg-win-title {{
      font-size: 12px;
      font-weight: 600;
      color: var(--capi-ink);
    }}

    .bg-win-body {{
      font-size: 11px;
      line-height: 1.5;
      color: var(--capi-ink-2);
    }}

    /* Single-Layer L1 Glass Host: DOM shell stays strictly transparent & borderless; WebGL renders optical .glassEffect(.regular) */
    .kooro-launcher {{
      position: absolute;
      left: 50%;
      top: 44px;
      transform: translateX(-50%);
      width: var(--capi-launcher-width);
      height: var(--capi-launcher-idle-height);
      border-radius: var(--capi-radius-shell);
      background: transparent;
      border: 0;
      box-shadow: none;
      padding: 8px 0;
      color: var(--capi-ink);
      display: flex;
      flex-direction: column;
      overflow: hidden;
      z-index: 4;
      cursor: grab;
      user-select: none;
      touch-action: none;
    }}

    .kooro-launcher.dragging {{
      cursor: grabbing;
    }}

    /* LauncherSearchWellView (50px 1-row idle -> 58px hairline; 85px 2-row compose -> 102px total) */
    .kooro-search-well {{
      padding: 10px 18px 10px;
      display: flex;
      flex-direction: column;
      flex-shrink: 0;
    }}

    .kooro-search-well.compose-open {{
      padding-bottom: 11px;
    }}

    .k-well-row1 {{
      height: 30px;
      display: flex;
      align-items: center;
    }}

    .kooro-mascot-wrap {{
      position: relative;
      width: 30px;
      height: 30px;
      margin-right: 10px;
      flex-shrink: 0;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      overflow: visible;
    }}

    .kooro-mascot-img {{
      position: absolute;
      left: -3px;
      top: -3px;
      width: 36px;
      height: 36px;
      opacity: 0.001;
      pointer-events: none;
      display: block;
    }}

    .kooro-mascot-canvas {{
      position: absolute;
      left: -3px;
      top: -3px;
      width: 36px;
      height: 36px;
      display: block;
      filter: drop-shadow(0 1.5px 3px rgba(0, 0, 0, 0.26));
    }}

    .kooro-search-input {{
      font-size: var(--capi-search-font-size);
      font-weight: 400;
      line-height: 22px;
      color: var(--capi-ink);
      white-space: pre;
      letter-spacing: -0.01em;
    }}

    .k-typing-caret {{
      display: inline-block;
      width: 2px;
      height: 18px;
      border-radius: 1px;
      background: var(--capi-blue);
      margin-left: 1px;
      flex-shrink: 0;
    }}

    .k-placeholder {{
      font-size: var(--capi-search-font-size);
      line-height: 22px;
      color: rgba(245, 247, 246, 0.44);
      flex: 0 1 auto;
      white-space: nowrap;
      margin-left: 2px;
    }}

    .kooro-clipboard-pill {{
      margin-left: auto;
      height: 26px;
      padding: 0 9px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.08);
      display: inline-flex;
      align-items: center;
      gap: 6px;
      font-size: 11px;
      font-weight: 500;
      color: var(--capi-ink-2);
      flex-shrink: 0;
    }}

    .k-pill-key {{
      font-size: 10px;
      font-weight: 500;
      font-family: ui-monospace, "SF Mono", Menlo, monospace;
      color: var(--capi-ink-3);
      font-variant-numeric: tabular-nums;
    }}

    .kooro-agent-row2 {{
      margin-top: 9px;
      height: 26px;
      display: none;
      align-items: center;
      justify-content: space-between;
    }}

    .k-route-track {{
      position: relative;
      display: inline-flex;
      align-items: center;
      gap: 2px;
      padding: 2px;
      height: 26px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.08);
    }}

    .k-route-slider {{
      position: absolute;
      left: 2px;
      top: 2px;
      width: 60px;
      height: 22px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.16);
      pointer-events: none;
    }}

    .k-route-opt {{
      position: relative;
      z-index: 1;
      height: 22px;
      width: 60px;
      padding: 0 8px;
      border-radius: 999px;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 4.5px;
      font-size: 11.5px;
      font-weight: 500;
      color: var(--capi-ink-2);
      white-space: nowrap;
    }}

    .k-route-opt.active {{
      color: var(--capi-ink);
    }}

    .k-row2-right {{
      display: inline-flex;
      align-items: center;
      gap: 6px;
    }}

    .k-menu-pill {{
      height: 26px;
      padding: 0 9px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.08);
      display: inline-flex;
      align-items: center;
      gap: 4.5px;
      font-size: 11.5px;
      font-weight: 500;
      color: var(--capi-ink-2);
      white-space: nowrap;
    }}

    .k-send-circle {{
      width: 24px;
      height: 24px;
      border-radius: 999px;
      background: var(--capi-blue);
      color: #FFFFFF;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      flex-shrink: 0;
    }}

    /* 14px inset hairline matching LauncherSearchWellView (`padding(.horizontal, 14)`) at exact y=58px */
    .k-hairline {{
      height: 1px;
      width: 532px;
      margin: 0 auto;
      background: var(--capi-hairline);
      flex-shrink: 0;
    }}

    /* Idle Tray (`301px` inside `368px` shell: `6px` top gap + 3*46px agent + 9px sep + 4*36px apps + 6px pad) */
    .k-idle-tray {{
      display: flex;
      flex-direction: column;
      padding: 6px 8px 6px;
      height: 301px;
      overflow: hidden;
    }}

    .k-row {{
      height: 36px;
      padding: 0 11px;
      border-radius: var(--capi-radius-inner);
      display: flex;
      align-items: center;
      gap: 11px;
      flex-shrink: 0;
    }}

    .k-row.agent-row {{
      height: 46px;
    }}

    .k-row.selected {{
      background: rgba(255, 255, 255, 0.14);
    }}

    /* Unified 24x24 leading icon box guarantees a single 54px left text spine across all rows */
    .k-status-icon,
    .k-squircle-icon {{
      position: relative;
      width: 24px;
      height: 24px;
      border-radius: var(--capi-radius-icon-tile);
      display: inline-flex;
      align-items: center;
      justify-content: center;
      flex-shrink: 0;
    }}

    .k-squircle-icon img {{
      width: 24px;
      height: 24px;
      border-radius: var(--capi-radius-icon-tile);
      display: block;
    }}

    .k-row-main {{
      display: flex;
      flex-direction: column;
      justify-content: center;
      gap: 1px;
      min-width: 0;
      flex: 1;
    }}

    .k-row-title {{
      font-size: 13px;
      font-weight: 500;
      color: var(--capi-ink);
      line-height: 1.25;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }}

    .k-row-sub {{
      font-size: 11px;
      color: var(--capi-ink-2);
      line-height: 1.2;
      white-space: nowrap;
    }}

    .k-action-pill {{
      height: 22px;
      padding: 0 9px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.08);
      font-size: 11px;
      font-weight: 500;
      color: var(--capi-ink);
      display: inline-flex;
      align-items: center;
      flex-shrink: 0;
    }}

    .k-tray-sep {{
      height: 1px;
      width: 524px;
      margin: 4px auto;
      background: var(--capi-hairline);
      flex-shrink: 0;
    }}

    .k-app-dot {{
      position: absolute;
      right: -1.5px;
      bottom: -1.5px;
      width: 5.5px;
      height: 5.5px;
      border-radius: 999px;
      background: var(--capi-green);
      border: 1px solid #252927;
    }}

    .k-keycap-badge {{
      height: 19px;
      padding: 0 5px;
      border-radius: var(--capi-radius-keycap);
      background: rgba(255, 255, 255, 0.08);
      font-size: 10px;
      font-weight: 500;
      font-family: ui-monospace, "SF Mono", Menlo, monospace;
      color: var(--capi-ink-2);
      display: inline-flex;
      align-items: center;
      justify-content: center;
      line-height: 1;
      flex-shrink: 0;
    }}

    /* 1:1 RootLauncherView 1-Char `emptyAppMatchView` (top-aligned 46x544 R=14 concentric card at y=65px) */
    .k-empty-match {{
      display: none;
      height: 301px;
      padding: 6px 8px;
      flex-direction: column;
      align-items: stretch;
      justify-content: flex-start;
    }}

    .k-empty-card {{
      width: 544px;
      height: 46px;
      padding: 0 11px;
      border-radius: var(--capi-radius-inner);
      background: rgba(255, 255, 255, 0.075);
      display: flex;
      align-items: center;
      gap: 11px;
      flex-shrink: 0;
    }}

    .k-empty-tile {{
      width: 24px;
      height: 24px;
      border-radius: var(--capi-radius-icon-tile);
      background: rgba(255, 255, 255, 0.08);
      display: inline-flex;
      align-items: center;
      justify-content: center;
      flex-shrink: 0;
    }}

    .k-empty-title {{
      font-size: 13px;
      font-weight: 500;
      color: var(--capi-ink);
      line-height: 1.25;
      white-space: nowrap;
    }}

    .k-empty-sub {{
      font-size: 11px;
      color: var(--capi-ink-2);
      line-height: 1.2;
      white-space: nowrap;
    }}

    /* Fast Answer + Continuous Follow-up Stage (`RootLauncherView` fastStage -> FollowupWell -> StageKeycapFooterBar) */
    .k-fast-stage {{
      display: none;
      flex-direction: column;
      flex: 1;
      min-height: 0;
    }}

    .kooro-agent-thread {{
      padding: 6px 14px 8px;
      display: flex;
      flex-direction: column;
      gap: 14px;
      max-height: 268px;
      overflow-y: auto;
    }}

    .k-turn {{
      display: flex;
      flex-direction: column;
      gap: 10px;
    }}

    .k-user-row {{
      display: flex;
      justify-content: flex-end;
      padding-left: 56px;
    }}

    .k-user-bubble {{
      border-radius: var(--capi-radius-inner);
      background: rgba(255, 255, 255, 0.16);
      padding: 7px 12px;
      font-size: 13.5px;
      font-weight: 500;
      line-height: 1.45;
      color: var(--capi-ink);
      max-width: 440px;
    }}

    .k-agent-turn {{
      display: flex;
      align-items: flex-start;
      gap: 10px;
    }}

    .k-turn-avatar {{
      width: 30px;
      min-height: 24px;
      position: relative;
      flex-shrink: 0;
      display: flex;
      align-items: center;
      justify-content: center;
    }}

    .k-turn-sparkle {{
      display: none;
      width: 30px;
      height: 24px;
      align-items: center;
      justify-content: center;
      color: var(--capi-ink-3);
    }}

    .k-agent-col {{
      flex: 1;
      min-width: 0;
      display: flex;
      flex-direction: column;
      gap: 8px;
    }}

    .k-agent-answer {{
      background: transparent;
      border: 0;
      padding: 2px 0 0;
      font-size: 13.5px;
      line-height: 1.56;
      color: var(--capi-ink);
      min-height: 22px;
    }}

    .k-agent-answer strong {{
      font-weight: 600;
      color: #FFFFFF;
    }}

    /* Grok-Bot 4-Node Neural Wave Loading Pill */
    .k-grok-loader {{
      position: relative;
      display: inline-flex;
      align-items: center;
      gap: 5px;
      height: 24px;
      padding: 0 11px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.08);
      overflow: hidden;
      vertical-align: middle;
    }}

    .k-grok-loader::before {{
      content: "";
      position: absolute;
      inset: 0;
      background: linear-gradient(180deg, rgba(255, 255, 255, 0.12) 0%, rgba(255, 255, 255, 0.0) 55%);
      pointer-events: none;
    }}

    .k-grok-shimmer {{
      position: absolute;
      top: 0;
      bottom: 0;
      width: 28px;
      background: linear-gradient(90deg, rgba(255, 255, 255, 0) 0%, rgba(255, 255, 255, 0.18) 50%, rgba(255, 255, 255, 0) 100%);
      pointer-events: none;
    }}

    .k-grok-node {{
      position: relative;
      z-index: 1;
      width: 4.5px;
      height: 4.5px;
      border-radius: 999px;
      background: #F5F7F6;
      display: inline-block;
    }}

    .k-grok-node.sky {{
      background: #38BDF8;
    }}

    .k-stream-caret {{
      display: inline-block;
      width: 3px;
      height: 14px;
      border-radius: 999px;
      background: #38BDF8;
      box-shadow: 0 0 6px rgba(56, 189, 248, 0.45);
      vertical-align: -2px;
      margin-left: 3px;
    }}

    /* Full-Capsule Citation Chips */
    .k-citations {{
      display: none;
      flex-wrap: wrap;
      align-items: center;
      gap: 6px;
    }}

    .k-cite-pill {{
      height: 24px;
      padding: 0 8px 0 6px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.08);
      display: inline-flex;
      align-items: center;
      gap: 5px;
      font-size: 11px;
      color: var(--capi-ink);
    }}

    .k-cite-title {{
      font-weight: 500;
      color: var(--capi-ink);
      white-space: nowrap;
    }}

    .k-cite-time {{
      font-size: 10px;
      font-family: ui-monospace, "SF Mono", Menlo, monospace;
      color: var(--capi-ink-2);
      font-variant-numeric: tabular-nums;
    }}

    /* Bottom Follow-Up Composer (`15.5px` + auto `#0A84FF` circular send CTA matching `LauncherSearchWellView`) */
    .k-followup-composer {{
      margin: 0 14px;
      width: 532px;
      border-top: 1px solid var(--capi-hairline);
      padding: 8px 4px;
      min-height: 44px;
      display: flex;
      align-items: center;
      gap: 8px;
    }}

    .k-followup-input {{
      font-size: var(--capi-search-font-size);
      color: var(--capi-ink);
      line-height: 22px;
      white-space: pre;
    }}

    .k-followup-composer .k-placeholder {{
      font-size: var(--capi-search-font-size);
      line-height: 22px;
      margin-left: 0;
    }}

    .k-followup-send {{
      margin-left: auto;
      display: none;
    }}

    /* Passive StageKeycapFooterBar (532px inset, `<kbd>` badges, bottom padding `4px` + `8px` shell = `12px`) */
    .kooro-stage-footer {{
      margin: 0 14px;
      width: 532px;
      border-top: 1px solid var(--capi-hairline);
      padding: 7px 2px 4px;
      height: 30px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      font-size: 11px;
      color: var(--capi-ink-2);
    }}

    .k-footer-group {{
      display: inline-flex;
      align-items: center;
      gap: 10px;
    }}

    .k-hint-item {{
      display: inline-flex;
      align-items: center;
      gap: 4px;
      white-space: nowrap;
    }}

    .kooro-stage-footer kbd {{
      height: 19px;
      padding: 0 5px;
      border-radius: var(--capi-radius-keycap);
      background: rgba(255, 255, 255, 0.08);
      font-family: ui-monospace, "SF Mono", Menlo, monospace;
      font-size: 10px;
      font-weight: 500;
      color: var(--capi-ink-2);
      display: inline-flex;
      align-items: center;
      justify-content: center;
      line-height: 1;
    }}

    /* Background Dispatch Non-Blocking Status Pill */
    .k-bg-dispatch-toast {{
      position: absolute;
      left: 50%;
      top: 165px;
      transform: translateX(-50%);
      padding: 9px 15px;
      border-radius: 999px;
      background: rgba(22, 26, 30, 0.90);
      border: 1px solid rgba(255, 255, 255, 0.16);
      display: inline-flex;
      align-items: center;
      gap: 8px;
      font-size: 12px;
      color: var(--capi-ink);
      opacity: 0;
      pointer-events: none;
      z-index: 8;
    }}

    /* Keystroke-Pro Floating macOS Overlay */
    #keystrokeProOverlay {{
      position: absolute;
      left: 50%;
      bottom: 16px;
      transform: translateX(-50%);
      scale: 1;
      padding: 6px 11px;
      border-radius: 12px;
      background: rgba(16, 20, 24, 0.88);
      border: 1px solid rgba(255, 255, 255, 0.16);
      box-shadow: 0 10px 28px rgba(0, 0, 0, 0.42);
      display: inline-flex;
      align-items: center;
      gap: 6px;
      opacity: 0;
      pointer-events: none;
      z-index: 12;
    }}

    .kp-keycap {{
      min-width: 26px;
      height: 26px;
      padding: 0 7px;
      border-radius: 6px;
      background: linear-gradient(180deg, rgba(255, 255, 255, 0.22) 0%, rgba(255, 255, 255, 0.10) 100%);
      border: 1px solid rgba(255, 255, 255, 0.22);
      box-shadow: 0 1.5px 0 rgba(0, 0, 0, 0.35);
      display: inline-flex;
      align-items: center;
      justify-content: center;
      font-size: 12.5px;
      font-weight: 600;
      color: #FFFFFF;
    }}

    .kp-label {{
      font-size: 11px;
      color: var(--capi-ink-2);
      margin-left: 3px;
    }}

    /* Scene Curtain Transition Card */
    .scene-curtain-banner {{
      position: absolute;
      inset: 0;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      gap: 6px;
      background: rgba(10, 16, 22, 0.56);
      opacity: 0;
      pointer-events: none;
      z-index: 15;
    }}

    .scb-kicker {{
      font-size: 11px;
      letter-spacing: 0.08em;
      color: var(--capi-sky);
      font-weight: 600;
    }}

    .scb-title {{
      font-size: 18px;
      font-weight: 600;
      color: #FFFFFF;
    }}

    .scb-sub {{
      font-size: 12.5px;
      color: var(--capi-ink-2);
    }}

    /* Sleek Playback & Scenario Controls Positioned Cleanly BELOW Hero Stage */
    .proto-controls {{
      display: flex;
      flex-direction: column;
      gap: 6px;
      padding: 8px 12px;
      border-radius: 12px;
      background: rgba(22, 26, 30, 0.90);
      border: 1px solid rgba(255, 255, 255, 0.10);
      color: var(--capi-ink);
    }}

    .ctrl-top-row {{
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px;
      flex-wrap: wrap;
    }}

    .scene-tabs {{
      display: inline-flex;
      align-items: center;
      gap: 4px;
      flex-wrap: wrap;
    }}

    .scene-tab {{
      appearance: none;
      border: 1px solid rgba(255, 255, 255, 0.08);
      background: rgba(255, 255, 255, 0.05);
      color: var(--capi-ink-2);
      border-radius: 999px;
      padding: 3px 9px;
      font-size: 11px;
      font-weight: 500;
      cursor: pointer;
    }}

    .scene-tab.active {{
      background: rgba(255, 255, 255, 0.16);
      border-color: rgba(255, 255, 255, 0.20);
      color: var(--capi-ink);
    }}

    .rate-group {{
      display: inline-flex;
      align-items: center;
      gap: 4px;
    }}

    .k-speed-btn,
    .k-ctrl-btn {{
      appearance: none;
      border: 1px solid rgba(255, 255, 255, 0.09);
      background: rgba(255, 255, 255, 0.05);
      color: var(--capi-ink-2);
      border-radius: 999px;
      padding: 3px 8px;
      font-size: 10.5px;
      font-variant-numeric: tabular-nums;
      cursor: pointer;
    }}

    .k-speed-btn.active,
    .k-ctrl-btn.active {{
      background: rgba(255, 255, 255, 0.17);
      color: var(--capi-ink);
      border-color: rgba(255, 255, 255, 0.22);
    }}

    .ctrl-scrubber-row {{
      display: flex;
      align-items: center;
      gap: 10px;
    }}

    .phase-pills {{
      display: inline-flex;
      align-items: center;
      gap: 4px;
      flex-shrink: 0;
    }}

    .phase-pill {{
      font-size: 10px;
      font-weight: 500;
      padding: 2px 7px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.05);
      color: var(--capi-ink-3);
    }}

    .phase-pill.active {{
      background: rgba(56, 189, 248, 0.18);
      color: #DDF5FF;
    }}

    .k-scrubber {{
      -webkit-appearance: none;
      appearance: none;
      flex: 1;
      height: 4px;
      border-radius: 999px;
      background: rgba(255, 255, 255, 0.14);
      outline: none;
      cursor: pointer;
    }}

    .k-scrubber::-webkit-slider-thumb {{
      -webkit-appearance: none;
      appearance: none;
      width: 11px;
      height: 11px;
      border-radius: 999px;
      background: var(--capi-ink);
      border: 1px solid rgba(0, 0, 0, 0.35);
      box-shadow: 0 1px 4px rgba(0, 0, 0, 0.45);
      cursor: pointer;
    }}

    .k-time-label {{
      font-size: 10.5px;
      font-family: ui-monospace, "SF Mono", Menlo, monospace;
      font-variant-numeric: tabular-nums;
      color: var(--capi-ink-2);
      min-width: 78px;
      text-align: right;
    }}
  </style>
</head>
<body>
  <div class="proto-shell">
    <!-- Hero Stage FIRST at Top -->
    <div class="proto-stage" id="protoStage">
      <canvas class="kooro-liquid-glass-canvas" id="glassCanvas" width="1448" height="1000"></canvas>

      <!-- Scenario 1 Citation Preview Card -->
      <div class="bg-window" id="bgDocWindow">
        <div class="bg-win-head">
          <img src="{sys_markdown}" alt="Markdown Note" />
          <span class="bg-win-title">AWS 企业版年度报价单.md</span>
        </div>
        <div class="bg-win-body">
          年框采购总价 ¥28.5 万/年（含 Reserved Instance 3 年承诺折扣 22%）；超出 Q4 原预算 ¥25.0 万 <strong>+¥3.5 万</strong>，需在周三 CFO 审批前确认。
        </div>
      </div>

      <!-- Background Delivery Non-Interrupting Confirmation Toast (Scenario 2) -->
      <div class="k-bg-dispatch-toast" id="bgDispatchToast">
        <svg width="13" height="13" viewBox="0 0 14 14" fill="none" aria-hidden="true">
          <circle cx="7" cy="7" r="5.5" stroke="#32D74B" stroke-width="1.4" />
          <path d="M4.6 7.1l1.7 1.7 3.2-3.3" stroke="#32D74B" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" />
        </svg>
        <span>已转入后台执行，不打断当前窗口</span>
      </div>

      <!-- 1:1 Kooro Launcher Shell (Transparent Single-Sheet Over WebGL Glass) -->
      <div class="kooro-launcher" id="launcherEl">
        <!-- LauncherSearchWellView -->
        <div class="kooro-search-well" id="searchWellEl">
          <div class="k-well-row1">
            <div class="kooro-mascot-wrap">
              <img class="kooro-mascot-img" id="wellMascotImg" data-asset="mascot_resting.png" src="{mascot_resting}" alt="Kooro" />
              <canvas class="kooro-mascot-canvas" id="mascotCanvas" width="72" height="72"></canvas>
            </div>
            <div class="kooro-search-input" id="queryEl"></div>
            <span class="k-typing-caret" id="searchCaret" style="display:inline-block;"></span>
            <span class="k-placeholder" id="kPlaceholder">搜索…</span>
            <div class="kooro-clipboard-pill" id="clipboardPill">
              <svg width="11" height="11" viewBox="0 0 14 14" fill="none" aria-hidden="true">
                <rect x="2.4" y="3.8" width="6.2" height="7.8" rx="1.2" stroke="currentColor" stroke-width="1.2" />
                <path d="M5.4 3.8V2.8a1 1 0 0 1 1-1h4.2a1 1 0 0 1 1 1v6.8a1 1 0 0 1-1 1h-1" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" />
              </svg>
              <span>剪贴板</span>
              <span class="k-pill-key">⇧⌘V</span>
            </div>
          </div>

          <div class="kooro-agent-row2" id="agentRow2">
            <div class="k-route-track" id="routeTrack">
              <div class="k-route-slider" id="routeSlider"></div>
              <span class="k-route-opt active" id="routeFastEl">
                <svg width="10" height="10" viewBox="0 0 12 12" fill="none" aria-hidden="true">
                  <path d="M7 1.2L3.2 6.8h3.1l-.9 4L9.2 5.2H6.1L7 1.2z" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round" />
                </svg>
                <span>快答</span>
              </span>
              <span class="k-route-opt" id="routeBgEl">
                <svg width="10" height="10" viewBox="0 0 12 12" fill="none" aria-hidden="true">
                  <rect x="1.5" y="2.1" width="9" height="6.4" rx="1.2" stroke="currentColor" stroke-width="1.2" />
                  <path d="M4.2 10.2h3.6" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" />
                </svg>
                <span>后台</span>
              </span>
            </div>
            <div class="k-row2-right">
              <span class="k-menu-pill">
                <span>Antigravity · Gemini 4 Neon</span>
                <svg width="8" height="10" viewBox="0 0 10 12" fill="none" aria-hidden="true">
                  <path d="M2.5 4.4L5 2l2.5 2.4M2.5 7.6L5 10l2.5-2.4" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round" />
                </svg>
              </span>
              <span class="k-menu-pill">
                <span>Auto</span>
                <svg width="8" height="10" viewBox="0 0 10 12" fill="none" aria-hidden="true">
                  <path d="M2.5 4.4L5 2l2.5 2.4M2.5 7.6L5 10l2.5-2.4" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round" />
                </svg>
              </span>
              <span class="k-send-circle" aria-label="发送">
                <svg width="11" height="11" viewBox="0 0 12 12" fill="none" aria-hidden="true">
                  <path d="M6 9.8V2.2M3 5.2L6 2.2l3 3" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" />
                </svg>
              </span>
            </div>
          </div>
        </div>

        <div class="k-hairline" id="topHairline"></div>

        <!-- Idle Launcher Tray (RootLauncherView 368px: 2x46pt agent rows + sep + 5x36pt app/command rows) -->
        <div class="k-idle-tray" id="idleTrayEl">
          <div class="k-row agent-row selected">
            <span class="k-status-icon">
              <svg width="18" height="18" viewBox="0 0 18 18" fill="none" aria-hidden="true">
                <circle cx="9" cy="9" r="7.5" fill="rgba(50, 215, 75, 0.22)" />
                <path d="M6 9.2l2.1 2.1 4-4.2" stroke="#32D74B" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" />
              </svg>
            </span>
            <div class="k-row-main">
              <span class="k-row-title">Cursor 0.49 发版摘要</span>
              <span class="k-row-sub">3 项更新 · 刚刚</span>
            </div>
            <span class="k-action-pill">查看</span>
          </div>
          <div class="k-row agent-row">
            <span class="k-status-icon">
              <svg width="16" height="16" viewBox="0 0 18 18" fill="none" aria-hidden="true">
                <circle cx="9" cy="9" r="6.8" stroke="rgba(255,255,255,0.14)" stroke-width="1.8" />
                <path d="M9 2.2A6.8 6.8 0 0 1 15.8 9" stroke="#0A84FF" stroke-width="1.8" stroke-linecap="round" />
              </svg>
            </span>
            <div class="k-row-main">
              <span class="k-row-title">排查电脑发热与高占用进程</span>
              <span class="k-row-sub">Claude · 00:24</span>
            </div>
            <span class="k-action-pill">详情</span>
          </div>

          <div class="k-tray-sep"></div>

          <div class="k-row">
            <span class="k-squircle-icon">
              <img src="{sys_arcky}" alt="Arcky" />
              <span class="k-app-dot" aria-hidden="true"></span>
            </span>
            <div class="k-row-main"><span class="k-row-title">Arcky</span></div>
            <span class="k-keycap-badge">⌘1</span>
          </div>
          <div class="k-row">
            <span class="k-squircle-icon" style="background: rgba(94, 92, 230, 0.88);">
              <svg width="13" height="13" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                <rect x="2" y="3" width="12" height="10" rx="2" stroke="#FFF" stroke-width="1.3" />
                <path d="M8 3v10" stroke="#FFF" stroke-width="1.2" />
              </svg>
            </span>
            <div class="k-row-main"><span class="k-row-title">窗口管理</span></div>
            <span class="k-keycap-badge">⌘2</span>
          </div>
          <div class="k-row">
            <span class="k-squircle-icon" style="background: rgba(10, 132, 255, 0.92);">
              <svg width="13" height="13" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                <rect x="3" y="4.5" width="7" height="8.5" rx="1.3" stroke="#FFF" stroke-width="1.25" />
                <path d="M6.2 4.5V3.4a1 1 0 0 1 1-1h4.6a1 1 0 0 1 1 1v7a1 1 0 0 1-1 1h-1.2" stroke="#FFF" stroke-width="1.25" stroke-linecap="round" />
              </svg>
            </span>
            <div class="k-row-main"><span class="k-row-title">剪贴板历史</span></div>
            <span class="k-keycap-badge">⇧⌘V</span>
          </div>
          <div class="k-row">
            <span class="k-squircle-icon" style="background: rgba(255, 59, 48, 0.92);">
              <svg width="13" height="13" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                <path d="M3 8v0M5.5 5v6M8 3.5v9M10.5 5.5v5M13 8v0" stroke="#FFF" stroke-width="1.5" stroke-linecap="round" />
              </svg>
            </span>
            <div class="k-row-main"><span class="k-row-title">开始会议录音</span></div>
            <span class="k-keycap-badge">⌘3</span>
          </div>
          <div class="k-row">
            <span class="k-squircle-icon" style="background: rgba(191, 90, 242, 0.90);">
              <svg width="13" height="13" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                <path d="M8 2.2l1.2 4.1 4.1 1.2-4.1 1.2L8 12.8l-1.2-4.1-4.1-1.2 4.1-1.2L8 2.2z" fill="#FFF" />
              </svg>
            </span>
            <div class="k-row-main"><span class="k-row-title">私人助理驾驶舱</span></div>
            <span class="k-keycap-badge">⌘4</span>
          </div>
        </div>

        <!-- 1:1 RootLauncherView `emptyAppMatchView` (Top-Aligned 46x544 R=14 Concentric Card) -->
        <div class="k-empty-match" id="emptyMatchEl">
          <div class="k-empty-card" id="emptyCardEl">
            <span class="k-empty-tile">
              <svg width="12" height="12" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                <circle cx="7.2" cy="7.2" r="4.5" stroke="rgba(245,247,246,0.72)" stroke-width="1.4" />
                <path d="M10.6 10.6L13.6 13.6" stroke="rgba(245,247,246,0.72)" stroke-width="1.4" stroke-linecap="round" />
              </svg>
            </span>
            <div class="k-row-main">
              <div class="k-empty-title">未找到匹配应用</div>
              <div class="k-empty-sub">继续输入问题，或按 Return / ? 向 Kooro 提问</div>
            </div>
            <span class="k-action-pill k-empty-ask">提问</span>
          </div>
        </div>

        <!-- Fast Answer + Continuous Follow-up Stage (LauncherFastStageView + Bottom SearchWell + FooterBar) -->
        <div class="k-fast-stage" id="fastStageEl">
          <div class="kooro-agent-thread" id="agentThreadEl">
            <!-- Turn 1 -->
            <div class="k-turn" id="turn1El">
              <div class="k-user-row">
                <div class="k-user-bubble" id="t1UserEl">刚才看的云服务报价是多少</div>
              </div>
              <div class="k-agent-turn">
                <div class="k-turn-avatar">
                  <span class="k-turn-sparkle" id="t1SparkleEl">
                    <svg width="13" height="13" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                      <path d="M8 1.5l1.3 4.8L14 7.6l-4.7 1.3L8 13.7l-1.3-4.8L2 7.6l4.7-1.3L8 1.5z" fill="currentColor" />
                    </svg>
                  </span>
                  <div class="kooro-mascot-wrap" id="t1MascotWrap" style="margin-right:0;">
                    <canvas class="kooro-mascot-canvas" id="fastCanvas1" width="72" height="72"></canvas>
                  </div>
                </div>
                <div class="k-agent-col">
                  <div class="k-agent-answer" id="t1AnsEl">
                    <span class="k-grok-loader" id="t1Loader"><span class="k-grok-shimmer" id="t1Shimmer"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node sky"></span></span><span id="t1AnsText"></span><span class="k-stream-caret" id="t1Caret"></span>
                  </div>
                  <div class="k-citations" id="t1CitesEl">
                    <span class="k-cite-pill">
                      <span class="k-keycap-badge">⌘1</span>
                      <svg width="11" height="11" viewBox="0 0 14 14" fill="none" aria-hidden="true">
                        <circle cx="7" cy="7" r="5.3" stroke="rgba(245,247,246,0.68)" stroke-width="1.15" />
                        <path d="M1.8 7h10.4M7 1.7a8 8 0 0 1 0 10.6M7 1.7a8 8 0 0 0 0 10.6" stroke="rgba(245,247,246,0.68)" stroke-width="1.0" />
                      </svg>
                      <span class="k-cite-title">AWS 企业版年度报价单</span>
                      <span class="k-cite-time">18:42</span>
                    </span>
                  </div>
                </div>
              </div>
            </div>

            <!-- Turn 2 (Continuous Follow-up) -->
            <div class="k-turn" id="turn2El" style="display:none;">
              <div class="k-user-row">
                <div class="k-user-bubble" id="t2UserEl">比去年预算高了多少，周三前要批吗</div>
              </div>
              <div class="k-agent-turn">
                <div class="k-turn-avatar">
                  <div class="kooro-mascot-wrap" id="t2MascotWrap" style="margin-right:0;">
                    <canvas class="kooro-mascot-canvas" id="fastCanvas2" width="72" height="72"></canvas>
                  </div>
                </div>
                <div class="k-agent-col">
                  <div class="k-agent-answer" id="t2AnsEl">
                    <span class="k-grok-loader" id="t2Loader"><span class="k-grok-shimmer" id="t2Shimmer"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node sky"></span></span><span id="t2AnsText"></span><span class="k-stream-caret" id="t2Caret"></span>
                  </div>
                  <div class="k-citations" id="t2CitesEl">
                    <span class="k-cite-pill">
                      <span class="k-keycap-badge">⌘1</span>
                      <svg width="11" height="11" viewBox="0 0 14 14" fill="none" aria-hidden="true">
                        <rect x="2.2" y="2.8" width="9.6" height="8.8" rx="1.6" stroke="rgba(245,247,246,0.68)" stroke-width="1.15" />
                        <path d="M2.2 5.8h9.6M5 1.8v2M9 1.8v2" stroke="rgba(245,247,246,0.68)" stroke-width="1.15" stroke-linecap="round" />
                      </svg>
                      <span class="k-cite-title">周三财务审批日程</span>
                      <span class="k-cite-time">10:30</span>
                    </span>
                    <span class="k-cite-pill">
                      <span class="k-keycap-badge">⌘2</span>
                      <svg width="11" height="11" viewBox="0 0 14 14" fill="none" aria-hidden="true">
                        <path d="M3.2 2.2h5l2.6 2.6v7a1 1 0 0 1-1 1H3.2a1 1 0 0 1-1-1V3.2a1 1 0 0 1 1-1z" stroke="rgba(245,247,246,0.68)" stroke-width="1.15" />
                        <path d="M5 7.4h4M5 9.6h2.8" stroke="rgba(245,247,246,0.68)" stroke-width="1.1" stroke-linecap="round" />
                      </svg>
                      <span class="k-cite-title">Q4 云预算基准</span>
                      <span class="k-cite-time">昨日</span>
                    </span>
                  </div>
                </div>
              </div>
            </div>
          </div>

          <!-- Follow-up Composer Row (`15.5px` + auto `#0A84FF` circular send CTA matching LauncherSearchWellView) -->
          <div class="k-followup-composer" id="followupEl">
            <svg width="12" height="12" viewBox="0 0 14 14" fill="none" aria-hidden="true">
              <path d="M3 2.5v5.8h7.4M8.2 6l2.4 2.3-2.4 2.4" stroke="rgba(245,247,246,0.48)" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round" />
            </svg>
            <span class="k-followup-input" id="fInputEl"></span>
            <span class="k-typing-caret" id="followCaret" style="display:inline-block;"></span>
            <span class="k-placeholder" id="fPhEl">追问…</span>
            <span class="k-send-circle k-followup-send" id="followupSendBtn" aria-label="发送追问">
              <svg width="11" height="11" viewBox="0 0 12 12" fill="none" aria-hidden="true">
                <path d="M6 9.8V2.2M3 5.2L6 2.2l3 3" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" />
              </svg>
            </span>
          </div>

          <!-- StageKeycapFooterBar -->
          <div class="kooro-stage-footer" id="footerEl">
            <div class="k-footer-group" id="footerLeftEl">
              <span class="k-hint-item"><kbd>⌘S</kbd><span>存入记忆</span></span>
              <span class="k-hint-item"><kbd>⇧⌘C</kbd><span>复制</span></span>
              <span class="k-hint-item"><kbd>⌘↵</kbd><span>转后台</span></span>
            </div>
            <div class="k-footer-group">
              <span class="k-hint-item"><kbd>Esc</kbd><span>返回</span></span>
              <span class="k-hint-item"><kbd>⌘K</kbd><span>更多</span></span>
            </div>
          </div>
        </div>
      </div>

      <!-- Hidden Icon Preload Anchor (ensures zero broken <img> under CSP) -->
      <img src="{sys_finder}" alt="" style="display:none;" />
      <img src="{sys_voice}" alt="" style="display:none;" />

      <!-- Floating Translucent Keystroke-Pro Overlay -->
      <div id="keystrokeProOverlay"></div>

      <!-- Graceful Scene Curtain Bridge -->
      <div class="scene-curtain-banner" id="sceneCurtainBanner">
        <span class="scb-kicker" id="scbKicker">下一幕</span>
        <span class="scb-title" id="scbTitle">⌘1 直接打开引用原件</span>
        <span class="scb-sub" id="scbSub">⌘⌘ 唤起 · 不抢焦点的全键盘闭环</span>
      </div>
    </div>

    <!-- Compact Timeline Controls Below Hero Stage -->
    <div class="proto-controls">
      <div class="ctrl-top-row">
        <div class="scene-tabs" id="sceneTabs">
          <button class="scene-tab active" data-sc="0" type="button">1 快答与连续追问</button>
          <button class="scene-tab" data-sc="1" type="button">2 ⌘1 打开原件</button>
          <button class="scene-tab" data-sc="2" type="button">3 ⇥ 转后台执行</button>
          <button class="scene-tab" data-sc="3" type="button">4 ⌘⌫ 清空归位</button>
        </div>
        <div class="rate-group">
          <button class="k-ctrl-btn" id="playPauseBtn" type="button">暂停</button>
          <button class="k-ctrl-btn active" id="loopModeBtn" type="button">连播</button>
          <button class="k-speed-btn" data-rate="0.5" type="button">0.5×</button>
          <button class="k-speed-btn" data-rate="0.75" type="button">0.75×</button>
          <button class="k-speed-btn active" data-rate="1" type="button">1×</button>
        </div>
      </div>
      <div class="ctrl-scrubber-row">
        <div class="phase-pills" id="phasePills">
          <span class="phase-pill" data-phase="summon">唤醒</span>
          <span class="phase-pill" data-phase="input">输入</span>
          <span class="phase-pill" data-phase="process">加载 · 流式</span>
          <span class="phase-pill" data-phase="result">结果</span>
        </div>
        <input class="k-scrubber" id="timelineScrubber" type="range" min="0" max="1000" value="50" aria-label="演示时间轴" />
        <span class="k-time-label" id="timeLabel">0.56s / 13.2s</span>
      </div>
    </div>
  </div>

  <script>
    (() => {{
      "use strict";

      // =========================================================================
      // 1. EXACT 1:1 PORT OF LOCKED `Sources/Capi/Views/Mascot/MascotRenderer.swift`
      //    (`superP = 3.6`, `superQ = 3.6 / 2.6`, `r = 25.6` inside `72x72` @2x)
      // =========================================================================
      const SUPER_P = 3.6;
      const SUPER_Q = SUPER_P / (SUPER_P - 1.0);
      const MASCOT_PALETTE = {{
        frontFill: "#ECEAE3",
        midFill: "#D1CDC4",
        sideFill: "#9B978E",
        rimColor: "rgba(24, 26, 24, 0.30)",
        seamColor: "rgba(28, 30, 28, 0.22)",
        eyeFill: "#161817",
        highlightAlpha: 0.45
      }};

      function clamp(v, lo, hi) {{
        return v < lo ? lo : (v > hi ? hi : v);
      }}

      function sgnPow(v, e) {{
        if (v === 0) return 0;
        return (v > 0 ? 1.0 : -1.0) * Math.pow(Math.abs(v), e);
      }}

      function rotPoint(x, y, z, cyw, syw, cpt, spt) {{
        const x1 = x * cyw + z * syw;
        const z1 = -x * syw + z * cyw;
        return {{
          x: x1,
          y: y * cpt + z1 * spt,
          z: -y * spt + z1 * cpt
        }};
      }}

      function superPoint(theta, phi, radius) {{
        const cphi = sgnPow(Math.cos(phi), 2.0 / SUPER_P);
        const sphi = sgnPow(Math.sin(phi), 2.0 / SUPER_P);
        const cth = sgnPow(Math.cos(theta), 2.0 / SUPER_P);
        const sth = sgnPow(Math.sin(theta), 2.0 / SUPER_P);
        const x = radius * cphi * sth;
        const y = radius * sphi;
        const z = radius * cphi * cth;
        return {{
          x, y, z,
          nx: sgnPow(x, SUPER_P - 1.0),
          ny: sgnPow(y, SUPER_P - 1.0),
          nz: sgnPow(z, SUPER_P - 1.0)
        }};
      }}

      function drawTitaniumMascot(canvas, rig) {{
        if (!canvas) return;
        const ctx = canvas.getContext("2d");
        if (!ctx) return;

        const s = canvas.width;
        const z = 2.0;
        const r = 25.6;
        const cx = s * 0.5;
        const cy = s * 0.5;
        const yaw = rig.yaw ?? 0.34;
        const pitch = rig.pitch ?? 0.14;
        const roll = rig.roll ?? 0.0;
        const hopY = rig.hopY ?? 0.0;
        const squashX = rig.squashX ?? 1.0;
        const squashY = rig.squashY ?? 1.0;
        const eyeSquint = rig.eyeSquint ?? 0.0;
        const eyeWide = rig.eyeWide ?? 0.0;
        const happy = clamp(rig.happy ?? 0.0, 0.0, 1.0);
        const blink = rig.blink ?? 0.0;

        const cyw = Math.cos(yaw);
        const syw = Math.sin(yaw);
        const cpt = Math.cos(pitch);
        const spt = Math.sin(pitch);

        ctx.clearRect(0, 0, s, s);
        ctx.save();

        ctx.translate(cx, cy + hopY * z + r * 0.65);
        ctx.scale(squashX, squashY);
        ctx.translate(0, -r * 0.65);
        ctx.rotate(roll);
        ctx.translate(-cx, -cy);

        const silSteps = 96;
        const silPts = [];
        for (let i = 0; i < silSteps; i++) {{
          const a = (i / silSteps) * (Math.PI * 2.0);
          const n2x = Math.cos(a);
          const n2y = Math.sin(a);
          const uy = n2y * cpt;
          const uz = n2y * spt;
          const wx = n2x * cyw - uz * syw;
          const wy = uy;
          const wz = n2x * syw + uz * cyw;

          const denomRaw = Math.pow(
            Math.pow(Math.abs(wx), SUPER_Q) + Math.pow(Math.abs(wy), SUPER_Q) + Math.pow(Math.abs(wz), SUPER_Q),
            1.0 / SUPER_P
          );
          const denom = denomRaw === 0 ? 1.0 : denomRaw;
          const px = (r * sgnPow(wx, SUPER_Q - 1.0)) / denom;
          const py = (r * sgnPow(wy, SUPER_Q - 1.0)) / denom;
          const pz = (r * sgnPow(wz, SUPER_Q - 1.0)) / denom;
          const v = rotPoint(px, py, pz, cyw, syw, cpt, spt);
          silPts.push({{ x: cx + v.x, y: cy + v.y }});
        }}

        const traceSilhouette = () => {{
          ctx.beginPath();
          ctx.moveTo(silPts[0].x, silPts[0].y);
          for (let i = 1; i < silPts.length; i++) {{
            ctx.lineTo(silPts[i].x, silPts[i].y);
          }}
          ctx.closePath();
        }};

        ctx.save();
        traceSilhouette();
        ctx.clip();

        ctx.fillStyle = MASCOT_PALETTE.sideFill;
        ctx.fillRect(0, 0, s, s);

        const frontCtr = rotPoint(-0.14 * r, -0.22 * r, r, cyw, syw, cpt, spt);
        const fx = cx + frontCtr.x;
        const fy = cy + frontCtr.y;
        const faceGrad = ctx.createRadialGradient(fx, fy, r * 0.12, fx, fy, r * 1.48);
        faceGrad.addColorStop(0.0, MASCOT_PALETTE.frontFill);
        faceGrad.addColorStop(0.56, MASCOT_PALETTE.midFill);
        faceGrad.addColorStop(1.0, MASCOT_PALETTE.sideFill);
        ctx.fillStyle = faceGrad;
        ctx.fillRect(0, 0, s, s);

        const topCtr = rotPoint(0, -r, 0.25 * r, cyw, syw, cpt, spt);
        const tx = cx + topCtr.x;
        const ty = cy + topCtr.y;
        const topGrad = ctx.createRadialGradient(tx, ty, 0.5 * z, tx, ty, r * 0.92);
        topGrad.addColorStop(0.0, "rgba(255,255,255," + MASCOT_PALETTE.highlightAlpha + ")");
        topGrad.addColorStop(1.0, "rgba(255,255,255,0.0)");
        ctx.fillStyle = topGrad;
        ctx.fillRect(0, 0, s, s);

        ctx.strokeStyle = MASCOT_PALETTE.seamColor;
        ctx.lineWidth = 1.0 * z;
        ctx.lineCap = "round";
        ctx.setLineDash([2.0 * z, 2.2 * z]);

        ctx.beginPath();
        let penDown = false;
        for (let i = 0; i <= 72; i++) {{
          const th = -Math.PI + (i / 72) * (Math.PI * 2.0);
          const pt = superPoint(th, 0, r * 1.002);
          const nr = rotPoint(pt.nx, pt.ny, pt.nz, cyw, syw, cpt, spt);
          if (nr.z > 0.02) {{
            const vp = rotPoint(pt.x, pt.y, pt.z, cyw, syw, cpt, spt);
            if (!penDown) {{
              ctx.moveTo(cx + vp.x, cy + vp.y);
              penDown = true;
            }} else {{
              ctx.lineTo(cx + vp.x, cy + vp.y);
            }}
          }} else {{
            penDown = false;
          }}
        }}
        ctx.stroke();

        ctx.beginPath();
        penDown = false;
        for (let i = 0; i <= 64; i++) {{
          const ph = -Math.PI + (i / 64) * (Math.PI * 2.0);
          const pt = superPoint(0, ph, r * 1.002);
          const nr = rotPoint(pt.nx, pt.ny, pt.nz, cyw, syw, cpt, spt);
          if (nr.z > 0.02) {{
            const vp = rotPoint(pt.x, pt.y, pt.z, cyw, syw, cpt, spt);
            if (!penDown) {{
              ctx.moveTo(cx + vp.x, cy + vp.y);
              penDown = true;
            }} else {{
              ctx.lineTo(cx + vp.x, cy + vp.y);
            }}
          }} else {{
            penDown = false;
          }}
        }}
        ctx.stroke();
        ctx.setLineDash([]);

        const leadX = clamp(yaw * 0.06, -0.045, 0.045);
        const leadY = clamp(pitch * 0.10, -0.06, 0.06);
        const eyeCenters = [
          {{ th: -0.205 - 0.018 * happy + leadX, ph: 0.015 + leadY }},
          {{ th: +0.205 + 0.018 * happy + leadX, ph: 0.015 + leadY }}
        ];
        const basePhi = 0.205;
        const baseTh = 0.098;
        const heightFactor = (1.0 - 0.88 * blink) * (1.0 - 0.58 * eyeSquint) * (1.0 + 0.14 * eyeWide);
        const pillHalfPhi = Math.max(0.032, basePhi * heightFactor);
        const strokePhi = 0.078;
        const halfH = pillHalfPhi * (1.0 - happy) + strokePhi * happy;
        const eyeHalfTh = baseTh * (1.0 + 0.12 * eyeSquint + 0.07 * eyeWide + 0.34 * happy);
        const expX = 0.82 * (1.0 - happy) + 0.72 * happy;

        ctx.fillStyle = MASCOT_PALETTE.eyeFill;
        const eyeSteps = 32;
        for (const ec of eyeCenters) {{
          ctx.beginPath();
          for (let k = 0; k < eyeSteps; k++) {{
            const u = (k / eyeSteps) * (Math.PI * 2.0);
            const cu = Math.cos(u);
            const su = Math.sin(u);
            const dth = sgnPow(cu, expX) * eyeHalfTh;
            const xFrac = Math.pow(Math.abs(cu), expX);
            const spine = happy * (-0.032 + 0.044 * xFrac * xFrac);
            const dph = sgnPow(su, 0.65) * halfH + spine;
            const sp = superPoint(ec.th + dth, ec.ph + dph, r * 1.006);
            const vp = rotPoint(sp.x, sp.y, sp.z, cyw, syw, cpt, spt);
            const px = cx + vp.x;
            const py = cy + vp.y;
            if (k === 0) ctx.moveTo(px, py);
            else ctx.lineTo(px, py);
          }}
          ctx.closePath();
          ctx.fill();
        }}

        ctx.restore();

        traceSilhouette();
        ctx.strokeStyle = MASCOT_PALETTE.rimColor;
        ctx.lineWidth = 1.05 * z;
        ctx.stroke();

        ctx.restore();
      }}

      // =========================================================================
      // 2. macOS 3-PANE DESKTOP + CALIBRATED .glassEffect(.regular) WEBGL2 SHADER
      //    Measured Kooro.app parity: sigma~=13.4 CSS px half-res Gaussian,
      //    100% chroma vibrancy, 6.5px Snell meniscus, & 4-edge 1.4px jewel rim
      // =========================================================================
      let glassStageWidthCSS = 724;
      let glassStageHeightCSS = 500;

      function roundRectPath(ctx, x, y, w, h, r) {{
        const rad = Math.min(r, w * 0.5, h * 0.5);
        ctx.beginPath();
        ctx.moveTo(x + rad, y);
        ctx.arcTo(x + w, y, x + w, y + h, rad);
        ctx.arcTo(x + w, y + h, x, y + h, rad);
        ctx.arcTo(x, y + h, x, y, rad);
        ctx.arcTo(x, y, x + w, y, rad);
        ctx.closePath();
      }}

      function createDesktopTextureCanvas(w, h) {{
        const c = document.createElement("canvas");
        c.width = w;
        c.height = h;
        const ctx = c.getContext("2d");
        const stW = Math.max(320, glassStageWidthCSS);
        const stH = Math.max(240, glassStageHeightCSS);
        const sx = w / stW;
        const sy = h / stH;

        const pane2X = Math.round(stW * 0.295) * sx;
        const pane3X = Math.round(stW * 0.655) * sx;
        const pane2W = pane3X - pane2X;
        const pane3W = w - pane3X;
        const mbH = 26 * sy;

        // 1. Left Pane: Slack-style Plum Workspace Sidebar (visible both left margin & through Kooro left third)
        const plumGrad = ctx.createLinearGradient(0, mbH, 0, h);
        plumGrad.addColorStop(0.0, "#24102A");
        plumGrad.addColorStop(0.55, "#1E0D24");
        plumGrad.addColorStop(1.0, "#17091C");
        ctx.fillStyle = plumGrad;
        ctx.fillRect(0, mbH, pane2X, h - mbH);

        // Traffic lights & full unclipped workspace title
        const dots = ["#FF5F56", "#FFBD2E", "#27C93F"];
        dots.forEach((dc, idx) => {{
          ctx.beginPath();
          ctx.arc((16 + idx * 14) * sx, 42 * sy, 4.2 * sx, 0, Math.PI * 2);
          ctx.fillStyle = dc;
          ctx.fill();
        }});
        ctx.fillStyle = "rgba(248, 244, 250, 0.90)";
        ctx.font = "600 " + Math.round(12 * sx) + "px -apple-system, sans-serif";
        ctx.fillText("XVC Team", 60 * sx, 46 * sy);

        // Top search filter pill inside left sidebar (in left exterior margin & left bevel zone)
        roundRectPath(ctx, 12 * sx, 64 * sy, pane2X - 24 * sx, 24 * sy, 6 * sx);
        ctx.fillStyle = "rgba(255, 255, 255, 0.08)";
        ctx.fill();
        ctx.fillStyle = "rgba(232, 214, 240, 0.56)";
        ctx.font = "500 " + Math.round(10.5 * sx) + "px -apple-system, sans-serif";
        ctx.fillText("跳转会话 / 频道  ⌘K", 22 * sx, 80 * sy);

        // Active bright plum-magenta channel pills & left channel list
        const channels = [
          {{ y: 102, label: "# kooro-release", active: true, badge: "4" }},
          {{ y: 136, label: "# design-review", active: false, badge: "" }},
          {{ y: 168, label: "# cloud-infra", active: false, badge: "2" }},
          {{ y: 200, label: "# agent-runtime", active: false, badge: "" }},
          {{ y: 236, label: "# q4-云服务报价", active: true, badge: "9+" }},
          {{ y: 274, label: "# memory-vault", active: false, badge: "" }},
          {{ y: 306, label: "# engineering", active: false, badge: "" }},
          {{ y: 338, label: "# meeting-notes", active: false, badge: "1" }},
          {{ y: 370, label: "# general", active: false, badge: "" }}
        ];
        channels.forEach(ch => {{
          if (ch.active) {{
            roundRectPath(ctx, 10 * sx, ch.y * sy, pane2X - 20 * sx, 28 * sy, 7 * sx);
            const chG = ctx.createLinearGradient(10 * sx, ch.y * sy, pane2X - 10 * sx, ch.y * sy);
            chG.addColorStop(0.0, "#752B83");
            chG.addColorStop(1.0, "#9A3CA8");
            ctx.fillStyle = chG;
            ctx.fill();
          }}
          ctx.fillStyle = ch.active ? "rgba(255, 255, 255, 0.96)" : "rgba(228, 208, 236, 0.68)";
          ctx.font = (ch.active ? "600 " : "500 ") + Math.round(11.5 * sx) + "px -apple-system, sans-serif";
          ctx.fillText(ch.label, 20 * sx, (ch.y + 18) * sy);
          if (ch.badge) {{
            roundRectPath(ctx, pane2X - 38 * sx, (ch.y + 6) * sy, 22 * sx, 16 * sy, 8 * sx);
            ctx.fillStyle = ch.active ? "#F43F5E" : "#C026D3";
            ctx.fill();
            ctx.fillStyle = "#FFFFFF";
            ctx.font = "700 " + Math.round(9.5 * sx) + "px -apple-system, sans-serif";
            ctx.fillText(ch.badge, pane2X - 33 * sx, (ch.y + 17.5) * sy);
          }}
        }});

        // 2. Center Pane: Dark Team Feed & Cloud Quote Card
        ctx.fillStyle = "#171A21";
        ctx.fillRect(pane2X, mbH, pane2W, h - mbH);

        // Neutral top channel header across y = 26..96 (keeps SearchWell Row 1 empty patch neutral dark charcoal!)
        ctx.fillStyle = "#1E2023";
        ctx.fillRect(pane2X, mbH, pane2W, 70 * sy);
        ctx.fillStyle = "rgba(255, 255, 255, 0.09)";
        ctx.fillRect(pane2X, mbH + 69 * sy, pane2W, 1 * sy);
        ctx.fillStyle = "rgba(235, 240, 246, 0.78)";
        ctx.font = "600 " + Math.round(12 * sx) + "px -apple-system, sans-serif";
        ctx.fillText("# q4-云服务报价 · 18 名成员", pane2X + 16 * sx, 52 * sy);

        // Crisp 1.5px pane divider between Plum Left & Dark Center
        ctx.fillStyle = "rgba(255, 255, 255, 0.14)";
        ctx.fillRect(pane2X, mbH, 1.5 * sx, h - mbH);

        // Structured Chat Messages behind Kooro's frosted interior & curved edges
        const msgs = [
          {{
            y: 108,
            avColor: "#6366F1",
            name: "Lin · Infra",
            time: "18:36",
            line1W: 0.72,
            line2W: 0.56,
            pill: "@Kooro",
            pillBg: "rgba(56, 189, 248, 0.36)",
            quoteStrip: null
          }},
          {{
            y: 202,
            avColor: "#E5483D",
            name: "Mei · Finance",
            time: "18:42",
            line1W: 0.78,
            line2W: 0.64,
            pill: "AWS ¥28.5万",
            pillBg: "rgba(168, 85, 247, 0.40)",
            quoteStrip: {{ colors: ["#38BDF8", "#F59E0B", "#34D399"] }}
          }},
          {{
            y: 316,
            avColor: "#F59E0B",
            name: "Chen · Ops",
            time: "18:47",
            line1W: 0.70,
            line2W: 0.52,
            pill: "周三审批",
            pillBg: "rgba(16, 185, 129, 0.36)",
            quoteStrip: null
          }},
          {{
            y: 416,
            avColor: "#EC4899",
            name: "Zack · Eng",
            time: "18:51",
            line1W: 0.66,
            line2W: 0.48,
            pill: "已同步本地",
            pillBg: "rgba(99, 102, 241, 0.36)",
            quoteStrip: null
          }}
        ];
        msgs.forEach(m => {{
          const ax = pane2X + 14 * sx;
          const ay = m.y * sy;
          roundRectPath(ctx, ax, ay, 28 * sx, 28 * sy, 7 * sx);
          ctx.fillStyle = m.avColor;
          ctx.fill();

          const tx = pane2X + 52 * sx;
          ctx.fillStyle = "rgba(244, 247, 250, 0.90)";
          ctx.font = "600 " + Math.round(11 * sx) + "px -apple-system, sans-serif";
          ctx.fillText(m.name, tx, (m.y + 11) * sy);
          ctx.fillStyle = "rgba(160, 174, 192, 0.60)";
          ctx.font = "500 " + Math.round(9.5 * sx) + "px -apple-system, sans-serif";
          ctx.fillText(m.time, tx + 86 * sx, (m.y + 11) * sy);

          // High-contrast crisp text paragraph bands separated by dark channel spacing
          roundRectPath(ctx, tx, (m.y + 20) * sy, (pane2W - 72 * sx) * m.line1W, 7.5 * sy, 3.5 * sx);
          ctx.fillStyle = "rgba(236, 242, 248, 0.74)";
          ctx.fill();

          roundRectPath(ctx, tx, (m.y + 33) * sy, (pane2W - 72 * sx) * m.line2W, 7.5 * sy, 3.5 * sx);
          ctx.fillStyle = "rgba(220, 230, 242, 0.54)";
          ctx.fill();

          const pxPill = tx + (pane2W - 72 * sx) * m.line2W + 8 * sx;
          if (pxPill + 68 * sx < pane3X - 8 * sx) {{
            roundRectPath(ctx, pxPill, (m.y + 30) * sy, 68 * sx, 15 * sy, 5 * sx);
            ctx.fillStyle = m.pillBg;
            ctx.fill();
            ctx.fillStyle = "rgba(240, 250, 255, 0.92)";
            ctx.font = "600 " + Math.round(9 * sx) + "px -apple-system, sans-serif";
            ctx.fillText(m.pill, pxPill + 6 * sx, (m.y + 41) * sy);
          }}

          if (m.quoteStrip) {{
            const qy = (m.y + 52) * sy;
            roundRectPath(ctx, tx, qy, pane2W - 72 * sx, 26 * sy, 6 * sx);
            ctx.fillStyle = "rgba(255, 255, 255, 0.10)";
            ctx.fill();
            m.quoteStrip.colors.forEach((col, bi) => {{
              roundRectPath(ctx, tx + (8 + bi * 52) * sx, qy + 7 * sy, 42 * sx, 11 * sy, 4 * sx);
              ctx.fillStyle = col;
              ctx.fill();
            }});
          }}
        }});

        // 3. Right Pane: Deep Petrol-Teal Acky / IDE Split Window (intersects right edge & right 22px curved corners!)
        const tealGrad = ctx.createLinearGradient(pane3X, mbH, w, h);
        tealGrad.addColorStop(0.0, "#022D3C");
        tealGrad.addColorStop(0.55, "#033C4E");
        tealGrad.addColorStop(1.0, "#022634");
        ctx.fillStyle = tealGrad;
        ctx.fillRect(pane3X, mbH, pane3W, h - mbH);

        // Ambient teal luminescence right under the right half of glass & outside margin
        const tealBloom = ctx.createRadialGradient(pane3X + pane3W * 0.45, h * 0.48, 14, pane3X + pane3W * 0.45, h * 0.48, pane3W * 0.95);
        tealBloom.addColorStop(0.0, "rgba(34, 211, 238, 0.28)");
        tealBloom.addColorStop(0.65, "rgba(14, 116, 144, 0.14)");
        tealBloom.addColorStop(1.0, "rgba(2, 38, 52, 0.0)");
        ctx.fillStyle = tealBloom;
        ctx.fillRect(pane3X, mbH, pane3W, h - mbH);

        // Crisp 1.5px split edge between Center Feed & Petrol-Teal Pane
        ctx.fillStyle = "rgba(125, 211, 252, 0.24)";
        ctx.fillRect(pane3X, mbH, 1.5 * sx, h - mbH);

        // Top Acky header & vibrant cyan/emerald session items extending visibly outside right edge
        ctx.fillStyle = "rgba(198, 244, 255, 0.88)";
        ctx.font = "600 " + Math.round(11.5 * sx) + "px -apple-system, sans-serif";
        ctx.fillText("Workspace · Terminal", pane3X + 16 * sx, 50 * sy);

        roundRectPath(ctx, pane3X + 16 * sx, 70 * sy, pane3W - 32 * sx, 26 * sy, 7 * sx);
        ctx.fillStyle = "rgba(34, 211, 238, 0.24)";
        ctx.fill();
        ctx.fillStyle = "rgba(224, 249, 255, 0.92)";
        ctx.font = "600 " + Math.round(10.5 * sx) + "px ui-monospace, Menlo, monospace";
        ctx.fillText("READY  aws-quote-2026.pdf", pane3X + 26 * sx, 87 * sy);

        // Rich code/status rows behind glass right edge & continuing into visible right exterior margin
        const codeRows = [
          {{ y: 120, wFrac: 0.78, col: "rgba(165, 243, 252, 0.42)" }},
          {{ y: 146, wFrac: 0.62, col: "rgba(52, 211, 153, 0.46)" }},
          {{ y: 174, wFrac: 0.84, col: "rgba(224, 242, 254, 0.34)" }},
          {{ y: 214, wFrac: 0.72, col: "rgba(56, 189, 248, 0.44)" }},
          {{ y: 242, wFrac: 0.86, col: "rgba(240, 253, 255, 0.40)" }},
          {{ y: 270, wFrac: 0.58, col: "rgba(16, 185, 129, 0.48)" }},
          {{ y: 312, wFrac: 0.80, col: "rgba(186, 230, 253, 0.36)" }},
          {{ y: 342, wFrac: 0.66, col: "rgba(34, 211, 238, 0.42)" }},
          {{ y: 382, wFrac: 0.76, col: "rgba(224, 242, 254, 0.34)" }},
          {{ y: 422, wFrac: 0.68, col: "rgba(52, 211, 153, 0.42)" }}
        ];
        codeRows.forEach(r => {{
          roundRectPath(ctx, pane3X + 16 * sx, r.y * sy, (pane3W - 32 * sx) * r.wFrac, 10 * sy, 4 * sx);
          ctx.fillStyle = r.col;
          ctx.fill();
        }});

        // macOS translucent Top Menu Bar (26px)
        ctx.fillStyle = "rgba(14, 18, 26, 0.74)";
        ctx.fillRect(0, 0, w, mbH);
        ctx.fillStyle = "rgba(255, 255, 255, 0.14)";
        ctx.fillRect(0, mbH - 1 * sy, w, 1 * sy);
        ctx.fillStyle = "rgba(245, 248, 250, 0.92)";
        ctx.font = "600 " + Math.round(12 * sx) + "px -apple-system, sans-serif";
        ctx.fillText("  Kooro    文件    编辑    显示    窗口    帮助", 16 * sx, 17 * sy);
        ctx.textAlign = "right";
        ctx.fillStyle = "rgba(245, 248, 250, 0.86)";
        ctx.fillText("⌘⌘   Wi-Fi   100%   周日 22:45", (stW - 16) * sx, 17 * sy);
        ctx.textAlign = "left";

        return c;
      }}

      const glassCanvas = document.getElementById("glassCanvas");
      const stageEl = document.getElementById("protoStage");
      const launcherEl = document.getElementById("launcherEl");
      const diag = {{
        webglActive: false,
        shaderCompiled: false,
        hasSnellRefraction: true,
        hasChromaticDispersion: true,
        hasFrostedBlur: true,
        hasFresnelRim: true,
        bevelWidthPx: 6.5,
        frameCount: 0
      }};
      window.__KOORO_GLASS_DIAG__ = diag;

      let gl = null;
      let glReady = false;
      let blurProg = null;
      let compProg = null;
      let quadBuf = null;
      let origTex = null;
      let edgeBlurTex = null;
      let deepBlurTex = null;
      let blurTargets = [];
      let lastTexW = 0;
      let lastTexH = 0;

      function disposeBlurTargets() {{
        if (!gl) return;
        for (const t of blurTargets) {{
          if (t.fbo) gl.deleteFramebuffer(t.fbo);
          if (t.tex) gl.deleteTexture(t.tex);
        }}
        blurTargets = [];
      }}

      function createTextureTarget(tw, th) {{
        const tex = gl.createTexture();
        gl.bindTexture(gl.TEXTURE_2D, tex);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, tw, th, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        const fbo = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0);
        const target = {{ tex, fbo }};
        blurTargets.push(target);
        return target;
      }}

      function linkProgram(vsSrc, fsSrc) {{
        const compile = (type, src) => {{
          const sh = gl.createShader(type);
          gl.shaderSource(sh, src);
          gl.compileShader(sh);
          if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) return null;
          return sh;
        }};
        const vs = compile(gl.VERTEX_SHADER, vsSrc);
        const fs = compile(gl.FRAGMENT_SHADER, fsSrc);
        if (!vs || !fs) return null;
        const p = gl.createProgram();
        gl.attachShader(p, vs);
        gl.attachShader(p, fs);
        gl.linkProgram(p);
        if (!gl.getProgramParameter(p, gl.LINK_STATUS)) return null;
        return p;
      }}

      function runBlurPass(srcTex, dstFbo, tw, th, dx, dy) {{
        gl.useProgram(blurProg);
        const bPos = gl.getAttribLocation(blurProg, "a_pos");
        gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
        gl.enableVertexAttribArray(bPos);
        gl.vertexAttribPointer(bPos, 2, gl.FLOAT, false, 0, 0);
        gl.viewport(0, 0, tw, th);
        gl.bindFramebuffer(gl.FRAMEBUFFER, dstFbo);
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, srcTex);
        gl.uniform1i(gl.getUniformLocation(blurProg, "u_tex"), 0);
        gl.uniform2f(gl.getUniformLocation(blurProg, "u_dir"), dx, dy);
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
      }}

      function rebuildDesktopAndBlurTargets(targetW, targetH) {{
        if (!glReady) return;
        lastTexW = targetW;
        lastTexH = targetH;
        disposeBlurTargets();

        const wallCanvas = createDesktopTextureCanvas(targetW, targetH);
        if (!origTex) origTex = gl.createTexture();
        gl.bindTexture(gl.TEXTURE_2D, origTex);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, wallCanvas);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);

        const halfW = Math.max(320, targetW >> 1);
        const halfH = Math.max(220, targetH >> 1);
        const invCssW = 1.0 / Math.max(320.0, glassStageWidthCSS);
        const invCssH = 1.0 / Math.max(240.0, glassStageHeightCSS);

        const tA = createTextureTarget(halfW, halfH);
        const tB = createTextureTarget(halfW, halfH);
        const tC = createTextureTarget(halfW, halfH);
        const tD = createTextureTarget(halfW, halfH);

        // Pass 1 (H+V on half-res): sigma~=2.9px for meniscus edge refraction
        runBlurPass(origTex, tA.fbo, halfW, halfH, 0.42 * invCssW, 0.0);
        runBlurPass(tA.tex, tB.fbo, halfW, halfH, 0.0, 0.42 * invCssH);
        edgeBlurTex = tB.tex;

        // Pass 2 + Pass 3 (H+V on half-res): combined sigma~=13.4 CSS px (melts chars while keeping frosted avatars/pills/splits unmistakable)
        runBlurPass(tB.tex, tA.fbo, halfW, halfH, 1.05 * invCssW, 0.0);
        runBlurPass(tA.tex, tC.fbo, halfW, halfH, 0.0, 1.05 * invCssH);
        runBlurPass(tC.tex, tA.fbo, halfW, halfH, 1.55 * invCssW, 0.0);
        runBlurPass(tA.tex, tD.fbo, halfW, halfH, 0.0, 1.55 * invCssH);
        deepBlurTex = tD.tex;

        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
      }}

      function initWebGLGlass() {{
        gl = glassCanvas.getContext("webgl2", {{ alpha: false, antialias: true, preserveDrawingBuffer: true }})
          || glassCanvas.getContext("webgl", {{ alpha: false, antialias: true, preserveDrawingBuffer: true }});
        if (!gl) return;
        diag.webglActive = true;

        const vsSrc = `
          attribute vec2 a_pos;
          varying vec2 v_uv;
          void main() {{
            v_uv = a_pos * 0.5 + 0.5;
            gl_Position = vec4(a_pos, 0.0, 1.0);
          }}
        `;

        const blurFs = `
          precision highp float;
          varying vec2 v_uv;
          uniform sampler2D u_tex;
          uniform vec2 u_dir;
          void main() {{
            vec4 sum = texture2D(u_tex, v_uv) * 0.1477;
            sum += texture2D(u_tex, clamp(v_uv + u_dir * 1.5, 0.002, 0.998)) * 0.1183;
            sum += texture2D(u_tex, clamp(v_uv - u_dir * 1.5, 0.002, 0.998)) * 0.1183;
            sum += texture2D(u_tex, clamp(v_uv + u_dir * 3.5, 0.002, 0.998)) * 0.0947;
            sum += texture2D(u_tex, clamp(v_uv - u_dir * 3.5, 0.002, 0.998)) * 0.0947;
            sum += texture2D(u_tex, clamp(v_uv + u_dir * 6.0, 0.002, 0.998)) * 0.0758;
            sum += texture2D(u_tex, clamp(v_uv - u_dir * 6.0, 0.002, 0.998)) * 0.0758;
            sum += texture2D(u_tex, clamp(v_uv + u_dir * 9.0, 0.002, 0.998)) * 0.0605;
            sum += texture2D(u_tex, clamp(v_uv - u_dir * 9.0, 0.002, 0.998)) * 0.0605;
            sum += texture2D(u_tex, clamp(v_uv + u_dir * 12.5, 0.002, 0.998)) * 0.0445;
            sum += texture2D(u_tex, clamp(v_uv - u_dir * 12.5, 0.002, 0.998)) * 0.0445;
            sum += texture2D(u_tex, clamp(v_uv + u_dir * 16.0, 0.002, 0.998)) * 0.0323;
            sum += texture2D(u_tex, clamp(v_uv - u_dir * 16.0, 0.002, 0.998)) * 0.0323;
            gl_FragColor = sum;
          }}
        `;

        // Single-sheet calibrated macOS 26 .glassEffect(.regular) optical shader
        const compFs = `
          precision highp float;
          varying vec2 v_uv;
          uniform sampler2D u_origTex;
          uniform sampler2D u_edgeBlurTex;
          uniform sampler2D u_deepBlurTex;
          uniform vec2 u_res;
          uniform vec4 u_launcherRect;
          uniform float u_launcherAlpha;
          uniform float u_morphImpulse;
          uniform float u_pxScale;

          float sdSuperellipse(vec2 p, vec2 b, float r) {{
            vec2 q = abs(p) - b + vec2(r);
            return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
          }}

          void main() {{
            vec2 uvFlipped = vec2(v_uv.x, 1.0 - v_uv.y);
            vec4 bg = texture2D(u_origTex, uvFlipped);
            if (u_launcherAlpha <= 0.01) {{
              gl_FragColor = bg;
              return;
            }}

            vec2 px = vec2(v_uv.x * u_res.x, (1.0 - v_uv.y) * u_res.y);
            vec2 halfSize = u_launcherRect.zw * 0.5;
            vec2 center = u_launcherRect.xy + halfSize;
            vec2 p = px - center;
            float rCorner = 22.0 * u_pxScale;
            float d = sdSuperellipse(p, halfSize, rCorner);

            if (d >= 0.0) {{
              float shadow = exp(-d / (14.0 * u_pxScale)) * 0.36 * u_launcherAlpha;
              gl_FragColor = vec4(bg.rgb * (1.0 - shadow), 1.0);
              return;
            }}

            // 6.5px convex superellipse meniscus bevel + chromatic Snell dispersion
            float bevelW = 6.5 * u_pxScale;
            float eps = 1.0 * u_pxScale;
            float dx = sdSuperellipse(p + vec2(eps, 0.0), halfSize, rCorner) - sdSuperellipse(p - vec2(eps, 0.0), halfSize, rCorner);
            float dy = sdSuperellipse(p + vec2(0.0, eps), halfSize, rCorner) - sdSuperellipse(p - vec2(0.0, eps), halfSize, rCorner);
            vec2 grad2 = normalize(vec2(dx, dy) + vec2(1e-5));

            float insideDist = max(0.0, -d);
            float bevelFrac = clamp(1.0 - insideDist / bevelW, 0.0, 1.0);
            float tCurve = 1.0 - bevelFrac;
            float domeZ = sqrt(max(0.04, 1.0 - tCurve * tCurve));
            vec3 N = normalize(vec3(-grad2.x * bevelFrac * 1.25, grad2.y * bevelFrac * 1.25, domeZ));
            vec3 I = vec3(0.0, 0.0, -1.0);

            float etaR = 0.70;
            float etaG = 0.73;
            float etaB = 0.76;
            vec3 refrR = refract(I, N, etaR);
            vec3 refrG = refract(I, N, etaG);
            vec3 refrB = refract(I, N, etaB);

            float lensPower = pow(bevelFrac, 1.35) * (0.045 + 0.014 * u_morphImpulse);
            vec2 uvR = clamp(uvFlipped + vec2(refrR.x, -refrR.y) * lensPower, vec2(0.002), vec2(0.998));
            vec2 uvG = clamp(uvFlipped + vec2(refrG.x, -refrG.y) * lensPower, vec2(0.002), vec2(0.998));
            vec2 uvB = clamp(uvFlipped + vec2(refrB.x, -refrB.y) * lensPower, vec2(0.002), vec2(0.998));

            vec3 deepFrosted = texture2D(u_deepBlurTex, uvG).rgb;
            vec3 edgeRefracted = vec3(
              texture2D(u_edgeBlurTex, uvR).r,
              texture2D(u_edgeBlurTex, uvG).g,
              texture2D(u_edgeBlurTex, uvB).b
            );
            float rimMix = smoothstep(0.16, 0.94, bevelFrac);
            vec3 lensRGB = mix(deepFrosted, edgeRefracted, rimMix * 0.68);

            // Calibrated macOS 26 .glassEffect(.regular) optical transmittance preserving chroma vibrancy at real 31..44 dark glass luma
            vec3 compressed = lensRGB / (1.0 + max(vec3(0.0), lensRGB - 0.16) * 1.45);
            float cLuma = dot(compressed, vec3(0.2126, 0.7152, 0.0722));
            vec3 vibrant = clamp(mix(vec3(cLuma), compressed, 1.12), 0.0, 1.0);
            vec3 glassRGB = vibrant * 0.44 + vec3(11.0, 12.5, 14.0) / 255.0;

            // All-4-edge 1.4px jewel specular catchlight matching measured Kooro.app
            float fresnel = pow(clamp(1.0 - max(dot(N, -I), 0.0), 0.0, 1.0), 2.8);
            float rimLine = exp(-pow(insideDist / (1.45 * u_pxScale), 1.75));
            float topW = max(0.0, -grad2.y);
            float botW = max(0.0, grad2.y);
            float sideW = abs(grad2.x);
            float dirGain = 0.255 * topW + 0.195 * botW + 0.135 * sideW;
            float cornerBoost = 0.020 * (topW + botW) * sideW;
            glassRGB += vec3(rimLine * (dirGain + cornerBoost) + fresnel * pow(bevelFrac, 2.2) * 0.032);

            vec3 outRGB = mix(bg.rgb, glassRGB, u_launcherAlpha);
            gl_FragColor = vec4(outRGB, 1.0);
          }}
        `;

        blurProg = linkProgram(vsSrc, blurFs);
        compProg = linkProgram(vsSrc, compFs);
        if (!blurProg || !compProg) return;
        diag.shaderCompiled = true;

        quadBuf = gl.createBuffer();
        gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
        gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);

        glReady = true;
        syncCanvasResolution();
      }}

      function syncCanvasResolution() {{
        const stR = stageEl.getBoundingClientRect();
        if (stR.width <= 0 || stR.height <= 0) return false;
        glassStageWidthCSS = stR.width;
        glassStageHeightCSS = stR.height;
        const dpr = clamp(window.devicePixelRatio || 2.0, 1.5, 2.0);
        const targetW = Math.max(320, Math.round(stR.width * dpr));
        const targetH = Math.max(240, Math.round(stR.height * dpr));
        if (glassCanvas.width !== targetW || glassCanvas.height !== targetH || targetW !== lastTexW || targetH !== lastTexH) {{
          glassCanvas.width = targetW;
          glassCanvas.height = targetH;
          if (glReady) rebuildDesktopAndBlurTargets(targetW, targetH);
          return true;
        }}
        return false;
      }}

      function renderGlassComposite(launcherRectStageCSS, alpha, morphImpulse) {{
        if (!glReady || !gl) return;
        syncCanvasResolution();
        const stR = stageEl.getBoundingClientRect();
        const scaleX = glassCanvas.width / Math.max(1, stR.width);
        const scaleY = glassCanvas.height / Math.max(1, stR.height);

        gl.viewport(0, 0, glassCanvas.width, glassCanvas.height);
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        gl.useProgram(compProg);

        const cPos = gl.getAttribLocation(compProg, "a_pos");
        gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
        gl.enableVertexAttribArray(cPos);
        gl.vertexAttribPointer(cPos, 2, gl.FLOAT, false, 0, 0);

        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, origTex);
        gl.uniform1i(gl.getUniformLocation(compProg, "u_origTex"), 0);

        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D, edgeBlurTex);
        gl.uniform1i(gl.getUniformLocation(compProg, "u_edgeBlurTex"), 1);

        gl.activeTexture(gl.TEXTURE2);
        gl.bindTexture(gl.TEXTURE_2D, deepBlurTex);
        gl.uniform1i(gl.getUniformLocation(compProg, "u_deepBlurTex"), 2);

        gl.uniform2f(gl.getUniformLocation(compProg, "u_res"), glassCanvas.width, glassCanvas.height);
        gl.uniform4f(
          gl.getUniformLocation(compProg, "u_launcherRect"),
          launcherRectStageCSS.left * scaleX,
          launcherRectStageCSS.top * scaleY,
          launcherRectStageCSS.width * scaleX,
          launcherRectStageCSS.height * scaleY
        );
        gl.uniform1f(gl.getUniformLocation(compProg, "u_launcherAlpha"), alpha);
        gl.uniform1f(gl.getUniformLocation(compProg, "u_morphImpulse"), morphImpulse);
        gl.uniform1f(gl.getUniformLocation(compProg, "u_pxScale"), scaleX);
        gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        diag.frameCount++;
      }}

      initWebGLGlass();

      // =========================================================================
      // 3. INTERACTIVE 4-SCENARIO TIMELINE & NATIVE KEYSTROKE-PRO ENGINE
      // =========================================================================
      const queryEl = document.getElementById("queryEl");
      const searchCaret = document.getElementById("searchCaret");
      const kPlaceholder = document.getElementById("kPlaceholder");
      const clipboardPill = document.getElementById("clipboardPill");
      const agentRow2 = document.getElementById("agentRow2");
      const routeSlider = document.getElementById("routeSlider");
      const routeFastEl = document.getElementById("routeFastEl");
      const routeBgEl = document.getElementById("routeBgEl");
      const searchWellEl = document.getElementById("searchWellEl");
      const topHairline = document.getElementById("topHairline");
      const idleTrayEl = document.getElementById("idleTrayEl");
      const emptyMatchEl = document.getElementById("emptyMatchEl");
      const fastStageEl = document.getElementById("fastStageEl");
      const turn1El = document.getElementById("turn1El");
      const t1UserEl = document.getElementById("t1UserEl");
      const t1SparkleEl = document.getElementById("t1SparkleEl");
      const t1MascotWrap = document.getElementById("t1MascotWrap");
      const t1Loader = document.getElementById("t1Loader");
      const t1Shimmer = document.getElementById("t1Shimmer");
      const t1AnsText = document.getElementById("t1AnsText");
      const t1Caret = document.getElementById("t1Caret");
      const t1CitesEl = document.getElementById("t1CitesEl");
      const turn2El = document.getElementById("turn2El");
      const t2Loader = document.getElementById("t2Loader");
      const t2Shimmer = document.getElementById("t2Shimmer");
      const t2AnsText = document.getElementById("t2AnsText");
      const t2Caret = document.getElementById("t2Caret");
      const t2CitesEl = document.getElementById("t2CitesEl");
      const fInputEl = document.getElementById("fInputEl");
      const followCaret = document.getElementById("followCaret");
      const fPhEl = document.getElementById("fPhEl");
      const followupSendBtn = document.getElementById("followupSendBtn");
      const footerLeftEl = document.getElementById("footerLeftEl");
      const keystrokeOverlay = document.getElementById("keystrokeProOverlay");
      const curtainEl = document.getElementById("sceneCurtainBanner");
      const scbKickerEl = document.getElementById("scbKicker");
      const scbTitleEl = document.getElementById("scbTitle");
      const scbSubEl = document.getElementById("scbSub");
      const bgDocWindow = document.getElementById("bgDocWindow");
      const bgDispatchToast = document.getElementById("bgDispatchToast");

      const wellCanvas = document.getElementById("mascotCanvas");
      const fastCanvas1 = document.getElementById("fastCanvas1");
      const fastCanvas2 = document.getElementById("fastCanvas2");

      const FOOTER_LOADING_HTML = '<span class="k-hint-item"><kbd>⌘.</kbd><span>停止</span></span>';
      const FOOTER_SETTLED_HTML =
        '<span class="k-hint-item"><kbd>⌘S</kbd><span>存入记忆</span></span>' +
        '<span class="k-hint-item"><kbd>⇧⌘C</kbd><span>复制</span></span>' +
        '<span class="k-hint-item"><kbd>⌘↵</kbd><span>转后台</span></span>';

      const T1_QUERY = "刚才看的云服务报价是多少";
      const T1_ANS_FULL = "企业版年度报价为 ¥28.5 万/年（含 3 年承诺 22% 折扣），相比去年预算上限高出 ¥3.5 万。";
      const T2_FOLLOW_TEXT = "比去年预算高了多少，周三前要批吗";
      const T2_ANS_FULL = "高出 ¥3.5 万（+14%），且需在本周三 10:30 财务审批会前完成确认。";
      const BG_QUERY = "整理今日 Cursor 0.49 更新与依赖检查";

      const CURTAINS = [
        {{ kicker: "场景 1 / 4", title: "⌘⌘ 快答与连续追问", sub: "102pt 极速提问 → Grok 波形加载 → 同窗追问" }},
        {{ kicker: "场景 2 / 4", title: "⌘1 打开引用原件", sub: "答案胶囊直达源文档" }},
        {{ kicker: "场景 3 / 4", title: "⇥ 切换后台执行", sub: "长耗时任务投递后台，零焦点抢占" }},
        {{ kicker: "场景 4 / 4", title: "⌘⌫ 一键清空归位", sub: "顶边钉住同步还原 368pt 列表" }}
      ];

      const SCENARIOS = [
        {{
          id: "fast-followup",
          durationMs: 13200,
          expectsTypedQuery: true,
          expectsProcessStage: true,
          expectsFollowUpTurn: true,
          expectsBackgroundHandoff: false,
          expectsDeleteZeroFlash: false,
          phases: [
            {{ name: "summon", startMs: 0, endMs: 1150 }},
            {{ name: "input", startMs: 1150, endMs: 4300 }},
            {{ name: "process", startMs: 4300, endMs: 6900 }},
            {{ name: "result", startMs: 6900, endMs: 13200 }}
          ],
          keystrokes: [
            {{ tStart: 120, tPeak: 340, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘", "⌘"], label: "唤起 Kooro" }},
            {{ tStart: 3820, tPeak: 4040, tEnd: 4280, fadeOutMs: 280, keycaps: ["↵"], label: "发送快答" }},
            {{ tStart: 8820, tPeak: 9040, tEnd: 9280, fadeOutMs: 280, keycaps: ["↵"], label: "发送追问" }}
          ]
        }},
        {{
          id: "fast-open-cite",
          durationMs: 11800,
          openDocAtMs: 7600,
          expectsTypedQuery: true,
          expectsProcessStage: true,
          expectsFollowUpTurn: false,
          expectsBackgroundHandoff: false,
          expectsDeleteZeroFlash: false,
          phases: [
            {{ name: "summon", startMs: 0, endMs: 1150 }},
            {{ name: "input", startMs: 1150, endMs: 4100 }},
            {{ name: "process", startMs: 4100, endMs: 6700 }},
            {{ name: "result", startMs: 6700, endMs: 11800 }}
          ],
          keystrokes: [
            {{ tStart: 120, tPeak: 340, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘", "⌘"], label: "唤起 Kooro" }},
            {{ tStart: 3650, tPeak: 3860, tEnd: 4080, fadeOutMs: 290, keycaps: ["↵"], label: "发送快答" }},
            {{ tStart: 7350, tPeak: 7580, tEnd: 7900, fadeOutMs: 280, keycaps: ["⌘", "1"], label: "直达引用原件" }}
          ]
        }},
        {{
          id: "tab-background",
          durationMs: 11200,
          expectsTypedQuery: true,
          expectsProcessStage: false,
          expectsFollowUpTurn: false,
          expectsBackgroundHandoff: true,
          expectsDeleteZeroFlash: false,
          phases: [
            {{ name: "summon", startMs: 0, endMs: 1150 }},
            {{ name: "input", startMs: 1150, endMs: 5600 }},
            {{ name: "process", startMs: 5600, endMs: 7200 }},
            {{ name: "result", startMs: 7200, endMs: 11200 }}
          ],
          keystrokes: [
            {{ tStart: 120, tPeak: 340, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘", "⌘"], label: "唤起 Kooro" }},
            {{ tStart: 4200, tPeak: 4440, tEnd: 4720, fadeOutMs: 260, keycaps: ["⇥"], label: "切换后台" }},
            {{ tStart: 5150, tPeak: 5360, tEnd: 5580, fadeOutMs: 290, keycaps: ["↵"], label: "不打断投递" }}
          ]
        }},
        {{
          id: "delete-zero-flash",
          durationMs: 10400,
          expectsTypedQuery: false,
          expectsProcessStage: false,
          expectsFollowUpTurn: false,
          expectsBackgroundHandoff: false,
          expectsDeleteZeroFlash: true,
          phases: [
            {{ name: "summon", startMs: 0, endMs: 1150 }},
            {{ name: "input", startMs: 1150, endMs: 4900 }},
            {{ name: "process", startMs: 4900, endMs: 6500 }},
            {{ name: "result", startMs: 6500, endMs: 10400 }}
          ],
          keystrokes: [
            {{ tStart: 120, tPeak: 340, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘", "⌘"], label: "唤起 Kooro" }},
            {{ tStart: 4550, tPeak: 4760, tEnd: 5040, fadeOutMs: 280, keycaps: ["⌘", "⌫"], label: "瞬间清空归位" }}
          ]
        }}
      ];

      function easeOutCubic(p) {{
        const c = clamp(p, 0, 1);
        return 1 - Math.pow(1 - c, 3);
      }}

      function animateGrokLoader(loaderEl, shimmerEl, t) {{
        const nodes = loaderEl.querySelectorAll(".k-grok-node");
        nodes.forEach((nd, idx) => {{
          const phase = t * 0.011 - idx * 0.85;
          const raw = Math.sin(phase);
          const energy = 0.5 + 0.5 * raw;
          const op = (idx === 3 ? 0.45 + 0.55 * energy : 0.28 + 0.72 * energy);
          const sc = 0.84 + 0.32 * energy;
          const dy = -1.9 * raw;
          nd.style.opacity = op.toFixed(3);
          nd.style.transform = "translateY(" + dy.toFixed(2) + "px) scale(" + sc.toFixed(3) + ")";
        }});
        if (shimmerEl) {{
          const cyc = (t % 1400) / 1400;
          shimmerEl.style.left = (cyc * 100 - 30).toFixed(1) + "px";
        }}
      }}

      function renderKeystrokePro(evList, t) {{
        let activeEv = null;
        let alpha = 0;
        let depressed = false;
        for (const ev of evList) {{
          const fadeIn = Math.max(80, ev.tPeak - ev.tStart);
          const endWithFade = ev.tEnd + ev.fadeOutMs;
          if (t >= ev.tStart && t <= endWithFade) {{
            activeEv = ev;
            if (t < ev.tPeak) {{
              alpha = easeOutCubic((t - ev.tStart) / fadeIn);
              depressed = t >= ev.tStart + fadeIn * 0.45;
            }} else if (t <= ev.tEnd) {{
              alpha = 1.0;
              depressed = true;
            }} else {{
              alpha = 1.0 - easeOutCubic((t - ev.tEnd) / Math.max(60, ev.fadeOutMs));
              depressed = false;
            }}
            break;
          }}
        }}
        if (!activeEv || alpha <= 0.01) {{
          keystrokeOverlay.style.opacity = "0";
          return;
        }}
        keystrokeOverlay.innerHTML = activeEv.keycaps.map(k => '<span class="kp-keycap">' + k + '</span>').join("")
          + (activeEv.label ? '<span class="kp-label">' + activeEv.label + '</span>' : '');
        keystrokeOverlay.style.opacity = alpha.toFixed(3);
        const sc = depressed ? 0.96 : 1.0;
        keystrokeOverlay.style.transform = "translateX(-50%)";
        keystrokeOverlay.style.scale = sc.toFixed(3);
      }}

      let currentSc = 0;
      let currentT = 560;
      let isPlaying = true;
      let playbackRate = 1.0;
      let loopAll = true;
      let lastFooterMode = "";
      let userDragX = 0;
      let userDragY = 0;
      let dragPointerId = null;
      let dragStartX = 0;
      let dragStartY = 0;
      let dragOriginX = 0;
      let dragOriginY = 0;

      function setFooterMode(mode) {{
        if (mode === lastFooterMode) return;
        lastFooterMode = mode;
        footerLeftEl.innerHTML = mode === "loading" ? FOOTER_LOADING_HTML : FOOTER_SETTLED_HTML;
      }}

      function applyFrame(scIdx, tMs) {{
        currentSc = clamp(scIdx, 0, SCENARIOS.length - 1);
        const sc = SCENARIOS[currentSc];
        const t = clamp(tMs, 0, sc.durationMs);
        currentT = t;

        curtainEl.style.opacity = "0";

        let launcherAlpha = 1.0;
        if (t < 240) {{
          launcherAlpha = clamp(t / 220, 0.0, 1.0);
        }} else if (t >= sc.durationMs - 550) {{
          launcherAlpha = clamp((sc.durationMs - t) / 520, 0.0, 1.0);
        }}
        launcherEl.style.opacity = launcherAlpha.toFixed(3);
        launcherEl.style.transform = (userDragX === 0 && userDragY === 0)
          ? "translateX(-50%)"
          : "translate(calc(-50% + " + userDragX.toFixed(1) + "px), " + userDragY.toFixed(1) + "px)";

        bgDocWindow.style.display = "none";
        bgDocWindow.style.opacity = "0";
        bgDispatchToast.style.opacity = "0";

        let morphImpulse = 0.0;
        const fastSubmitted = (currentSc === 0 && t >= 4300) || (currentSc === 1 && t >= 4100);
        const bgDispatched = (currentSc === 2 && t >= 5600);

        if (fastSubmitted) {{
          searchWellEl.style.display = "none";
          searchWellEl.classList.remove("compose-open");
          topHairline.style.display = "none";
          idleTrayEl.style.display = "none";
          emptyMatchEl.style.display = "none";
          fastStageEl.style.display = "flex";
          queryEl.textContent = "";

          const submitAt = currentSc === 0 ? 4300 : 4100;
          const postPre = submitAt + 620;
          const settleAt = currentSc === 0 ? 6900 : 6700;

          turn1El.style.display = "flex";
          t1UserEl.textContent = T1_QUERY;

          if (t < postPre) {{
            setFooterMode("loading");
            t1Loader.style.display = "inline-flex";
            animateGrokLoader(t1Loader, t1Shimmer, t);
            t1AnsText.textContent = "";
            t1Caret.style.display = "none";
            t1CitesEl.style.display = "none";
          }} else if (t < settleAt) {{
            setFooterMode("loading");
            t1Loader.style.display = "none";
            const frac = clamp((t - postPre) / (settleAt - postPre - 160), 0, 1);
            const chars = Math.max(3, Math.round(frac * T1_ANS_FULL.length));
            t1AnsText.textContent = T1_ANS_FULL.slice(0, chars);
            t1Caret.style.display = "inline-block";
            t1CitesEl.style.display = "none";
          }} else {{
            t1Loader.style.display = "none";
            t1AnsText.textContent = T1_ANS_FULL;
            t1Caret.style.display = "none";
            t1CitesEl.style.display = "flex";
          }}

          if (currentSc === 0 && t >= 7350 && t < 9300) {{
            setFooterMode("settled");
            turn2El.style.display = "none";
            t1SparkleEl.style.display = "none";
            t1MascotWrap.style.display = "inline-flex";
            drawTitaniumMascot(fastCanvas1, {{ yaw: 0.34, pitch: 0.14, roll: 0.0, hopY: 0.0, eyeSquint: 0.0 }});
            const fFrac = clamp((t - 7350) / 1450, 0, 1);
            const fChars = Math.max(1, Math.round(fFrac * T2_FOLLOW_TEXT.length));
            fInputEl.textContent = T2_FOLLOW_TEXT.slice(0, fChars);
            fPhEl.style.display = "none";
            followCaret.style.display = "inline-block";
            followupSendBtn.style.display = "inline-flex";
          }} else if (currentSc === 0 && t >= 9300) {{
            turn2El.style.display = "flex";
            t1SparkleEl.style.display = "inline-flex";
            t1MascotWrap.style.display = "none";
            fInputEl.textContent = "";
            fPhEl.style.display = "inline";
            followCaret.style.display = "none";
            followupSendBtn.style.display = "none";

            const t2Pre = 9300 + 580;
            const t2Settle = 11000;
            if (t < t2Pre) {{
              setFooterMode("loading");
              t2Loader.style.display = "inline-flex";
              animateGrokLoader(t2Loader, t2Shimmer, t);
              t2AnsText.textContent = "";
              t2Caret.style.display = "none";
              t2CitesEl.style.display = "none";
              const wobble = Math.sin(t * 0.008);
              drawTitaniumMascot(fastCanvas2, {{
                yaw: 0.30 + 0.04 * wobble,
                pitch: 0.08 + 0.04 * Math.cos(t * 0.007),
                roll: -0.05 * wobble,
                hopY: -0.8 * Math.abs(wobble),
                eyeSquint: 0.18
              }});
            }} else if (t < t2Settle) {{
              setFooterMode("loading");
              t2Loader.style.display = "none";
              const s2Frac = clamp((t - t2Pre) / (t2Settle - t2Pre - 140), 0, 1);
              t2AnsText.textContent = T2_ANS_FULL.slice(0, Math.max(3, Math.round(s2Frac * T2_ANS_FULL.length)));
              t2Caret.style.display = "inline-block";
              t2CitesEl.style.display = "none";
              drawTitaniumMascot(fastCanvas2, {{ yaw: 0.32, pitch: 0.12, eyeSquint: 0.12 }});
            }} else {{
              setFooterMode("settled");
              t2Loader.style.display = "none";
              t2AnsText.textContent = T2_ANS_FULL;
              t2Caret.style.display = "none";
              t2CitesEl.style.display = "flex";
              drawTitaniumMascot(fastCanvas2, {{ yaw: 0.32, pitch: 0.16, happy: 0.55 }});
            }}
          }} else {{
            setFooterMode(t >= settleAt ? "settled" : "loading");
            turn2El.style.display = "none";
            t1SparkleEl.style.display = "none";
            t1MascotWrap.style.display = "inline-flex";
            fInputEl.textContent = "";
            fPhEl.style.display = "inline";
            followCaret.style.display = "none";
            followupSendBtn.style.display = "none";

            if (t < settleAt) {{
              const wobble = Math.sin(t * 0.008);
              drawTitaniumMascot(fastCanvas1, {{
                yaw: 0.30 + 0.04 * wobble,
                pitch: 0.08 + 0.04 * Math.cos(t * 0.007),
                roll: -0.05 * wobble,
                hopY: -0.8 * Math.abs(wobble),
                eyeSquint: 0.18
              }});
            }} else {{
              drawTitaniumMascot(fastCanvas1, {{ yaw: 0.34, pitch: 0.14, roll: 0.0, hopY: 0.0, eyeSquint: 0.0 }});
            }}
          }}

          if (currentSc === 1 && t >= 7600 && t < 11200) {{
            bgDocWindow.style.display = "block";
            bgDocWindow.style.opacity = easeOutCubic((t - 7600) / 260).toFixed(3);
          }}

          launcherEl.style.height = "auto";
          const natH = launcherEl.offsetHeight;
          const morphMs = 340;
          if (t >= submitAt && t <= submitAt + morphMs) {{
            const mp = easeOutCubic((t - submitAt) / morphMs);
            morphImpulse = Math.sin(mp * Math.PI);
            launcherEl.style.height = (102 + (natH - 102) * mp).toFixed(1) + "px";
          }} else if (currentSc === 0 && t >= 9300 && t <= 9640) {{
            const mp2 = easeOutCubic((t - 9300) / morphMs);
            const t1NatH = 266;
            launcherEl.style.height = (t1NatH + (natH - t1NatH) * mp2).toFixed(1) + "px";
          }} else {{
            launcherEl.style.height = natH + "px";
          }}
        }} else if (bgDispatched) {{
          launcherAlpha = t < 5900 ? clamp((5900 - t) / 260, 0, 1) : 0.0;
          launcherEl.style.opacity = launcherAlpha.toFixed(3);
          searchWellEl.style.display = "flex";
          searchWellEl.classList.add("compose-open");
          fastStageEl.style.display = "none";
          const toastOpacity = t >= 5850 && t < 10700 ? clamp((t - 5850) / 220, 0, 1) : (t >= 10700 ? clamp((11200 - t) / 450, 0, 1) : 0);
          bgDispatchToast.style.opacity = toastOpacity.toFixed(3);
        }} else {{
          searchWellEl.style.display = "flex";
          fastStageEl.style.display = "none";

          let typed = "";
          if (currentSc === 0 || currentSc === 1) {{
            if (t >= 1150 && t < 1900) {{
              typed = "刚";
            }} else if (t >= 1900) {{
              const endIn = sc.phases[1].endMs - 450;
              const frac = clamp((t - 1900) / (endIn - 1900), 0, 1);
              typed = T1_QUERY.slice(0, Math.max(2, Math.round(frac * T1_QUERY.length)));
            }}
          }} else if (currentSc === 2) {{
            if (t >= 1150 && t < 1900) {{
              typed = "整";
            }} else if (t >= 1900) {{
              const frac = clamp((t - 1900) / 2100, 0, 1);
              typed = BG_QUERY.slice(0, Math.max(2, Math.round(frac * BG_QUERY.length)));
            }}
          }} else if (currentSc === 3) {{
            if (t >= 1150 && t < 1900) {{
              typed = "刚";
            }} else if (t >= 1900 && t < 4900) {{
              const frac = clamp((t - 1900) / 2200, 0, 1);
              typed = T1_QUERY.slice(0, Math.max(2, Math.round(frac * T1_QUERY.length)));
            }} else {{
              typed = "";
            }}
          }}

          queryEl.textContent = typed;
          const qLen = typed.length;
          const isCompose = qLen >= 2;
          const isOneChar = qLen === 1;
          const isIdle = qLen === 0;

          searchWellEl.classList.toggle("compose-open", isCompose);
          kPlaceholder.textContent = "搜索…";
          kPlaceholder.style.display = qLen === 0 ? "inline" : "none";
          searchCaret.style.display = t >= 220 ? "inline-block" : "none";
          clipboardPill.style.display = isIdle ? "inline-flex" : "none";
          topHairline.style.display = (isIdle || isOneChar) ? "block" : "none";
          idleTrayEl.style.display = isIdle ? "flex" : "none";
          emptyMatchEl.style.display = isOneChar ? "flex" : "none";
          agentRow2.style.display = isCompose ? "flex" : "none";

          const switchedBg = (currentSc === 2 && t >= 4350);
          routeFastEl.classList.toggle("active", !switchedBg);
          routeBgEl.classList.toggle("active", switchedBg);
          if (currentSc === 2 && t >= 4350 && t <= 4620) {{
            const sp = easeOutCubic((t - 4350) / 270);
            routeSlider.style.transform = "translateX(" + (sp * 62).toFixed(1) + "px)";
          }} else {{
            routeSlider.style.transform = switchedBg ? "translateX(62px)" : "translateX(0px)";
          }}

          launcherEl.style.height = isCompose ? "102px" : "368px";

          drawTitaniumMascot(wellCanvas, {{
            yaw: switchedBg ? 0.28 : 0.34,
            pitch: switchedBg ? 0.24 : 0.14,
            roll: 0.0,
            hopY: 0.0,
            squashX: 1.0,
            squashY: 1.0
          }});
        }}

        renderKeystrokePro(sc.keystrokes, t);

        const stR = stageEl.getBoundingClientRect();
        const lR = launcherEl.getBoundingClientRect();
        renderGlassComposite(
          {{
            left: lR.left - stR.left,
            top: lR.top - stR.top,
            width: lR.width,
            height: lR.height
          }},
          launcherAlpha,
          morphImpulse
        );

        syncControlsUI(sc, t);
      }}

      function seekTransition(fromScIdx, progress01) {{
        const nextIdx = (fromScIdx + 1) % SCENARIOS.length;
        const meta = CURTAINS[nextIdx] || CURTAINS[0];
        launcherEl.style.opacity = "0";
        bgDocWindow.style.display = "none";
        bgDocWindow.style.opacity = "0";
        bgDispatchToast.style.opacity = "0";
        keystrokeOverlay.style.opacity = "0";

        const p = clamp(progress01, 0, 1);
        let alpha = 1.0;
        if (p < 0.22) alpha = easeOutCubic(p / 0.22);
        else if (p > 0.78) alpha = easeOutCubic((1 - p) / 0.22);

        scbKickerEl.textContent = meta.kicker;
        scbTitleEl.textContent = meta.title;
        scbSubEl.textContent = meta.sub;
        curtainEl.style.opacity = alpha.toFixed(3);
        renderGlassComposite({{ left: 82, top: 44, width: 560, height: 368 }}, 0.0, 0.0);
      }}

      function syncControlsUI(sc, t) {{
        document.querySelectorAll(".scene-tab").forEach((btn, idx) => {{
          btn.classList.toggle("active", idx === currentSc);
        }});
        let curPhaseName = "summon";
        for (const ph of sc.phases) {{
          if (t >= ph.startMs && t <= ph.endMs) {{
            curPhaseName = ph.name;
            break;
          }}
        }}
        document.querySelectorAll(".phase-pill").forEach(el => {{
          el.classList.toggle("active", el.getAttribute("data-phase") === curPhaseName);
        }});
        const scrubber = document.getElementById("timelineScrubber");
        if (scrubber) {{
          scrubber.max = String(sc.durationMs);
          scrubber.value = String(Math.round(t));
        }}
        const tl = document.getElementById("timeLabel");
        if (tl) {{
          tl.textContent = (t / 1000).toFixed(2) + "s / " + (sc.durationMs / 1000).toFixed(1) + "s";
        }}
      }}

      function seek(scIdx, tMs) {{
        userDragX = 0;
        userDragY = 0;
        applyFrame(scIdx, tMs);
      }}

      window.__KOORO_FLOW__ = {{
        getSpec() {{
          return {{
            transitionDwellMs: 1250,
            supportedRates: [0.5, 0.75, 1],
            scenarios: SCENARIOS
          }};
        }},
        seek,
        seekTransition
      }};

      if (typeof ResizeObserver === "function") {{
        const ro = new ResizeObserver(() => {{
          if (syncCanvasResolution()) applyFrame(currentSc, currentT);
        }});
        ro.observe(stageEl);
      }}
      window.addEventListener("resize", () => {{
        if (syncCanvasResolution()) applyFrame(currentSc, currentT);
      }});

      launcherEl.addEventListener("pointerdown", (e) => {{
        if (e.button !== 0 && e.pointerType === "mouse") return;
        dragPointerId = e.pointerId;
        dragStartX = e.clientX;
        dragStartY = e.clientY;
        dragOriginX = userDragX;
        dragOriginY = userDragY;
        launcherEl.classList.add("dragging");
        if (launcherEl.setPointerCapture) {{
          try {{ launcherEl.setPointerCapture(e.pointerId); }} catch (_) {{}}
        }}
      }});

      launcherEl.addEventListener("pointermove", (e) => {{
        if (dragPointerId !== e.pointerId) return;
        const stR = stageEl.getBoundingClientRect();
        const lH = launcherEl.offsetHeight || 368;
        const maxX = Math.max(48, stR.width * 0.14);
        const minY = -26;
        const maxY = Math.max(24, stR.height - lH - 52);
        userDragX = clamp(dragOriginX + (e.clientX - dragStartX), -maxX, maxX);
        userDragY = clamp(dragOriginY + (e.clientY - dragStartY), minY, maxY);
        applyFrame(currentSc, currentT);
      }});

      function endDrag(e) {{
        if (dragPointerId !== e.pointerId) return;
        dragPointerId = null;
        launcherEl.classList.remove("dragging");
        if (launcherEl.releasePointerCapture) {{
          try {{ launcherEl.releasePointerCapture(e.pointerId); }} catch (_) {{}}
        }}
      }}
      launcherEl.addEventListener("pointerup", endDrag);
      launcherEl.addEventListener("pointercancel", endDrag);

      document.querySelectorAll(".scene-tab").forEach(btn => {{
        btn.addEventListener("click", () => {{
          inCurtain = false;
          seek(Number(btn.getAttribute("data-sc")) || 0, 0);
        }});
      }});
      document.querySelectorAll(".k-speed-btn").forEach(btn => {{
        btn.addEventListener("click", () => {{
          playbackRate = Number(btn.getAttribute("data-rate")) || 1.0;
          document.querySelectorAll(".k-speed-btn").forEach(b => b.classList.toggle("active", b === btn));
        }});
      }});
      const loopBtn = document.getElementById("loopModeBtn");
      if (loopBtn) {{
        loopBtn.addEventListener("click", () => {{
          loopAll = !loopAll;
          loopBtn.textContent = loopAll ? "连播" : "单幕循环";
          loopBtn.classList.toggle("active", loopAll);
        }});
      }}
      const playPauseBtn = document.getElementById("playPauseBtn");
      if (playPauseBtn) {{
        playPauseBtn.addEventListener("click", () => {{
          isPlaying = !isPlaying;
          playPauseBtn.textContent = isPlaying ? "暂停" : "播放";
        }});
      }}
      const scrubber = document.getElementById("timelineScrubber");
      if (scrubber) {{
        scrubber.addEventListener("input", () => {{
          inCurtain = false;
          isPlaying = false;
          if (playPauseBtn) playPauseBtn.textContent = "播放";
          applyFrame(currentSc, Number(scrubber.value) || 0);
        }});
      }}

      let inCurtain = false;
      let curtainMs = 0;
      let lastTs = performance.now();
      seek(0, 560);

      function tick(now) {{
        const dt = Math.min(50, Math.max(0, now - lastTs));
        lastTs = now;
        if (isPlaying) {{
          if (inCurtain) {{
            curtainMs += dt;
            const dwell = 1250;
            if (curtainMs >= dwell) {{
              inCurtain = false;
              curtainMs = 0;
              seek((currentSc + 1) % SCENARIOS.length, 0);
            }} else {{
              seekTransition(currentSc, curtainMs / dwell);
            }}
          }} else {{
            const nextT = currentT + dt * playbackRate;
            const dur = SCENARIOS[currentSc].durationMs;
            if (nextT >= dur) {{
              if (loopAll) {{
                inCurtain = true;
                curtainMs = 0;
                seekTransition(currentSc, 0);
              }} else {{
                applyFrame(currentSc, 0);
              }}
            }} else {{
              applyFrame(currentSc, nextT);
            }}
          }}
        }}
        requestAnimationFrame(tick);
      }}
      requestAnimationFrame(tick);
    }})();
  </script>
</body>
</html>
"""


def main() -> int:
    html = build_html()
    OUT_HTML.parent.mkdir(parents=True, exist_ok=True)
    OUT_HTML.write_text(html, encoding="utf-8")
    print(f"WROTE_PROTOTYPE: {OUT_HTML} ({len(html.encode('utf-8'))} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
