import AppKit
import SwiftUI

/// Spring-physics facial and body pose rig driving the 3D Titanium Silver cube mascot.
struct MascotRig: Equatable, Sendable {
    var yaw: Double = 0.34
    var pitch: Double = 0.14
    var roll: Double = 0.0
    var hopY: Double = 0.0
    var squashX: Double = 1.0
    var squashY: Double = 1.0
    var eyeSquint: Double = 0.0
    var eyeWide: Double = 0.0
    /// Continuous mouthless Pixar-EVE-style happy crescent morph in `[0, 1]`.
    var happy: Double = 0.0
    var blink: Double = 0.0

    static let resting = MascotRig()

    static let happyPreview = MascotRig(
        yaw: 0.28,
        pitch: 0.16,
        roll: -0.07,
        happy: 1.0
    )

    static let thinkingPreview = MascotRig(
        yaw: 0.24,
        pitch: -0.10,
        roll: -0.12,
        eyeSquint: 0.58
    )
}

/// Locked machined Titanium Silver surface palette matching the validated HTML prototype.
struct MascotPalette: Sendable {
    let frontFill: Color
    let midFill: Color
    let sideFill: Color
    let rimColor: Color
    let seamColor: Color
    let eyeFill: Color
    let highlightAlpha: Double

    static let titanium = MascotPalette(
        frontFill: Color(hex: 0xECEAE3),
        midFill: Color(hex: 0xD1CDC4),
        sideFill: Color(hex: 0x9B978E),
        rimColor: Color(red: 24 / 255, green: 26 / 255, blue: 24 / 255, opacity: 0.30),
        seamColor: Color(red: 28 / 255, green: 30 / 255, blue: 28 / 255, opacity: 0.22),
        eyeFill: Color(hex: 0x161817),
        highlightAlpha: 0.46
    )
}

/// Exact 3D superellipsoid mascot renderer (`|x|^p + |y|^p + |z|^p = R^p`) with curved construction
/// seams, bottom-pivoted squash/stretch + hop transform, and continuous solid EVE-style eye morphing.
enum MascotRenderer {
    private static let superP: Double = 3.6
    private static let superQ: Double = superP / (superP - 1.0)

    static func draw(
        in context: inout GraphicsContext,
        size: CGFloat,
        radius: CGFloat,
        designSize: CGFloat? = nil,
        zoom: CGFloat = 1.0,
        palette: MascotPalette = .titanium,
        rig: MascotRig = .resting
    ) {
        let s = Double(size)
        let ds = Double(designSize ?? size)
        let z = Double(max(0.5, zoom))
        let r = Double(radius)
        let cx = s * 0.5
        let cy = s * 0.5
        let yaw = rig.yaw
        let pitch = rig.pitch

        let cyw = cos(yaw)
        let syw = sin(yaw)
        let cpt = cos(pitch)
        let spt = sin(pitch)

        context.drawLayer { bodyLayer in
            // Bottom-pivoted Pixar squash-stretch + vertical hop + expressive head tilt
            bodyLayer.translateBy(x: cx, y: cy + rig.hopY * z + r * 0.65)
            bodyLayer.scaleBy(x: rig.squashX, y: rig.squashY)
            bodyLayer.translateBy(x: 0, y: -r * 0.65)
            bodyLayer.rotate(by: Angle(radians: rig.roll))
            bodyLayer.translateBy(x: -cx, y: -cy)

            // 1. Exact curved outer silhouette polygon via dual support mapping
            let silSteps = s > 40.0 ? 96 : 64
            var silPoints: [CGPoint] = []
            silPoints.reserveCapacity(silSteps)

            for i in 0..<silSteps {
                let a = (Double(i) / Double(silSteps)) * (Double.pi * 2.0)
                let n2x = cos(a)
                let n2y = sin(a)
                let uy = n2y * cpt
                let uz = n2y * spt
                let wx = n2x * cyw - uz * syw
                let wy = uy
                let wz = n2x * syw + uz * cyw

                let denomRaw = pow(
                    pow(abs(wx), superQ) + pow(abs(wy), superQ) + pow(abs(wz), superQ),
                    1.0 / superP
                )
                let denom = denomRaw == 0 ? 1.0 : denomRaw

                let px = (r * sgnPow(wx, superQ - 1.0)) / denom
                let py = (r * sgnPow(wy, superQ - 1.0)) / denom
                let pz = (r * sgnPow(wz, superQ - 1.0)) / denom
                let v = rotPoint(x: px, y: py, z: pz, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                silPoints.append(CGPoint(x: cx + v.x, y: cy + v.y))
            }

            var silhouettePath = Path()
            if let first = silPoints.first {
                silhouettePath.move(to: first)
                for pt in silPoints.dropFirst() {
                    silhouettePath.addLine(to: pt)
                }
                silhouettePath.closeSubpath()
            }

            // 2. Clipped 3D machined titanium bevel shading + eyes
            bodyLayer.drawLayer { clipped in
                clipped.clip(to: silhouettePath)

                let fullRect = Path(CGRect(x: 0, y: 0, width: s, height: s))
                clipped.fill(fullRect, with: .color(palette.sideFill))

                let frontCtr = rotPoint(x: -0.14 * r, y: -0.22 * r, z: r, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                let faceCenter = CGPoint(x: cx + frontCtr.x, y: cy + frontCtr.y)
                let faceGradient = Gradient(stops: [
                    .init(color: palette.frontFill, location: 0.0),
                    .init(color: palette.midFill, location: 0.56),
                    .init(color: palette.sideFill, location: 1.0)
                ])
                clipped.fill(
                    fullRect,
                    with: .radialGradient(
                        faceGradient,
                        center: faceCenter,
                        startRadius: r * 0.12,
                        endRadius: r * 1.48
                    )
                )

                // Subtle upper catchlight
                if ds >= 24.0 {
                    let topCtr = rotPoint(x: 0, y: -r, z: 0.25 * r, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                    let topCenter = CGPoint(x: cx + topCtr.x, y: cy + topCtr.y)
                    let topGradient = Gradient(colors: [
                        .white.opacity(palette.highlightAlpha),
                        .white.opacity(0.0)
                    ])
                    clipped.fill(
                        fullRect,
                        with: .radialGradient(
                            topGradient,
                            center: topCenter,
                            startRadius: 0.5 * z,
                            endRadius: r * 0.92
                        )
                    )
                }

                // 3. Curved dashed meridian & equator construction seams
                if ds >= 26.0 {
                    let seamStyle = StrokeStyle(lineWidth: 1.0 * z, lineCap: .round, dash: [2.0 * z, 2.2 * z])

                    var eqPath = Path()
                    var penDown = false
                    let eqSteps = 72
                    for i in 0...eqSteps {
                        let th = -Double.pi + (Double(i) / Double(eqSteps)) * (Double.pi * 2.0)
                        let pt = superPoint(theta: th, phi: 0, radius: r * 1.002)
                        let nr = rotPoint(x: pt.nx, y: pt.ny, z: pt.nz, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                        if nr.z > 0.02 {
                            let vp = rotPoint(x: pt.x, y: pt.y, z: pt.z, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                            let target = CGPoint(x: cx + vp.x, y: cy + vp.y)
                            if !penDown {
                                eqPath.move(to: target)
                                penDown = true
                            } else {
                                eqPath.addLine(to: target)
                            }
                        } else {
                            penDown = false
                        }
                    }
                    clipped.stroke(eqPath, with: .color(palette.seamColor), style: seamStyle)

                    var merPath = Path()
                    penDown = false
                    let merSteps = 64
                    for i in 0...merSteps {
                        let ph = -Double.pi + (Double(i) / Double(merSteps)) * (Double.pi * 2.0)
                        let pt = superPoint(theta: 0, phi: ph, radius: r * 1.002)
                        let nr = rotPoint(x: pt.nx, y: pt.ny, z: pt.nz, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                        if nr.z > 0.02 {
                            let vp = rotPoint(x: pt.x, y: pt.y, z: pt.z, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                            let target = CGPoint(x: cx + vp.x, y: cy + vp.y)
                            if !penDown {
                                merPath.move(to: target)
                                penDown = true
                            } else {
                                merPath.addLine(to: target)
                            }
                        } else {
                            penDown = false
                        }
                    }
                    clipped.stroke(merPath, with: .color(palette.seamColor), style: seamStyle)
                }

                // 4. Mouthless 3D-projected solid eyes with continuous EVE-style crescent smile morphing
                let leadX = clamp(yaw * 0.06, -0.045, 0.045)
                let leadY = clamp(pitch * 0.10, -0.06, 0.06)
                let h = clamp(rig.happy, 0.0, 1.0)
                let eyeCenters: [(th: Double, ph: Double)] = [
                    (-0.205 - 0.018 * h + leadX, 0.015 + leadY),
                    (+0.205 + 0.018 * h + leadX, 0.015 + leadY)
                ]

                let basePhi = ds >= 24.0 ? 0.205 : 0.25
                let baseTh = ds >= 24.0 ? 0.098 : 0.118
                let heightFactor = (1.0 - 0.88 * rig.blink) * (1.0 - 0.58 * rig.eyeSquint) * (1.0 + 0.14 * rig.eyeWide)
                let pillHalfPhi = max(0.032, basePhi * heightFactor)
                let strokePhi = ds >= 24.0 ? 0.078 : 0.092
                let halfH = pillHalfPhi * (1.0 - h) + strokePhi * h
                let eyeHalfTh = baseTh * (1.0 + 0.12 * rig.eyeSquint + 0.07 * rig.eyeWide + 0.34 * h)
                let expX = 0.82 * (1.0 - h) + 0.72 * h

                let eyeSteps = 32
                for ec in eyeCenters {
                    var eyePath = Path()
                    for k in 0..<eyeSteps {
                        let u = (Double(k) / Double(eyeSteps)) * (Double.pi * 2.0)
                        let cu = cos(u)
                        let su = sin(u)
                        let dth = sgnPow(cu, expX) * eyeHalfTh
                        let xFrac = pow(abs(cu), expX)
                        let spine = h * (-0.032 + 0.044 * xFrac * xFrac)
                        let dph = sgnPow(su, 0.65) * halfH + spine
                        let sp = superPoint(theta: ec.th + dth, phi: ec.ph + dph, radius: r * 1.006)
                        let vp = rotPoint(x: sp.x, y: sp.y, z: sp.z, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                        let pt = CGPoint(x: cx + vp.x, y: cy + vp.y)
                        if k == 0 {
                            eyePath.move(to: pt)
                        } else {
                            eyePath.addLine(to: pt)
                        }
                    }
                    eyePath.closeSubpath()
                    clipped.fill(eyePath, with: .color(palette.eyeFill))
                }
            }

            // 5. Crisp tonal outline
            bodyLayer.stroke(
                silhouettePath,
                with: .color(palette.rimColor),
                lineWidth: (ds >= 26.0 ? 1.05 : 0.75) * z
            )
        }
    }

    /// Renders a crisp monochrome template silhouette of the 3D mascot with punched-out expressive eyes
    /// so macOS 26 menu bars and Increase Contrast automatically adapt tint and vibrancy.
    static func drawTemplateSilhouette(
        in context: inout GraphicsContext,
        size: CGFloat,
        radius: CGFloat,
        designSize: CGFloat? = nil,
        zoom: CGFloat = 1.0,
        rig: MascotRig = .resting
    ) {
        let s = Double(size)
        let ds = Double(designSize ?? size)
        let z = Double(max(0.5, zoom))
        let r = Double(radius)
        let cx = s * 0.5
        let cy = s * 0.5
        let yaw = rig.yaw
        let pitch = rig.pitch
        let cyw = cos(yaw)
        let syw = sin(yaw)
        let cpt = cos(pitch)
        let spt = sin(pitch)

        context.drawLayer { bodyLayer in
            bodyLayer.translateBy(x: cx, y: cy + rig.hopY * z + r * 0.65)
            bodyLayer.scaleBy(x: rig.squashX, y: rig.squashY)
            bodyLayer.translateBy(x: 0, y: -r * 0.65)
            bodyLayer.rotate(by: Angle(radians: rig.roll))
            bodyLayer.translateBy(x: -cx, y: -cy)

            let silSteps = s > 40.0 ? 96 : 64
            var silPoints: [CGPoint] = []
            silPoints.reserveCapacity(silSteps)

            for i in 0..<silSteps {
                let a = (Double(i) / Double(silSteps)) * (Double.pi * 2.0)
                let n2x = cos(a)
                let n2y = sin(a)
                let uy = n2y * cpt
                let uz = n2y * spt
                let wx = n2x * cyw - uz * syw
                let wy = uy
                let wz = n2x * syw + uz * cyw

                let denomRaw = pow(
                    pow(abs(wx), superQ) + pow(abs(wy), superQ) + pow(abs(wz), superQ),
                    1.0 / superP
                )
                let denom = denomRaw == 0 ? 1.0 : denomRaw

                let px = (r * sgnPow(wx, superQ - 1.0)) / denom
                let py = (r * sgnPow(wy, superQ - 1.0)) / denom
                let pz = (r * sgnPow(wz, superQ - 1.0)) / denom
                let v = rotPoint(x: px, y: py, z: pz, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                silPoints.append(CGPoint(x: cx + v.x, y: cy + v.y))
            }

            var silhouettePath = Path()
            if let first = silPoints.first {
                silhouettePath.move(to: first)
                for pt in silPoints.dropFirst() {
                    silhouettePath.addLine(to: pt)
                }
                silhouettePath.closeSubpath()
            }

            bodyLayer.fill(silhouettePath, with: .color(.black))

            // Punch out expressive 3D-projected eyes using destinationOut inside the isolated layer
            let leadX = clamp(yaw * 0.06, -0.045, 0.045)
            let leadY = clamp(pitch * 0.10, -0.06, 0.06)
            let h = clamp(rig.happy, 0.0, 1.0)
            let eyeCenters: [(th: Double, ph: Double)] = [
                (-0.205 - 0.018 * h + leadX, 0.015 + leadY),
                (+0.205 + 0.018 * h + leadX, 0.015 + leadY)
            ]

            let basePhi = ds >= 24.0 ? 0.205 : 0.26
            let baseTh = ds >= 24.0 ? 0.098 : 0.126
            let heightFactor = (1.0 - 0.88 * rig.blink) * (1.0 - 0.58 * rig.eyeSquint) * (1.0 + 0.14 * rig.eyeWide)
            let pillHalfPhi = max(0.036, basePhi * heightFactor)
            let strokePhi = ds >= 24.0 ? 0.078 : 0.098
            let halfH = pillHalfPhi * (1.0 - h) + strokePhi * h
            let eyeHalfTh = baseTh * (1.0 + 0.12 * rig.eyeSquint + 0.07 * rig.eyeWide + 0.34 * h)
            let expX = 0.82 * (1.0 - h) + 0.72 * h

            var cutoutLayer = bodyLayer
            cutoutLayer.blendMode = .destinationOut
            let eyeSteps = 32
            for ec in eyeCenters {
                var eyePath = Path()
                for k in 0..<eyeSteps {
                    let u = (Double(k) / Double(eyeSteps)) * (Double.pi * 2.0)
                    let cu = cos(u)
                    let su = sin(u)
                    let dth = sgnPow(cu, expX) * eyeHalfTh
                    let xFrac = pow(abs(cu), expX)
                    let spine = h * (-0.032 + 0.044 * xFrac * xFrac)
                    let dph = sgnPow(su, 0.65) * halfH + spine
                    let sp = superPoint(theta: ec.th + dth, phi: ec.ph + dph, radius: r * 1.006)
                    let vp = rotPoint(x: sp.x, y: sp.y, z: sp.z, cyw: cyw, syw: syw, cpt: cpt, spt: spt)
                    let pt = CGPoint(x: cx + vp.x, y: cy + vp.y)
                    if k == 0 {
                        eyePath.move(to: pt)
                    } else {
                        eyePath.addLine(to: pt)
                    }
                }
                eyePath.closeSubpath()
                cutoutLayer.fill(eyePath, with: .color(.black))
            }
        }
    }

    @MainActor
    static func renderMenuBarImage(
        pointSize: CGFloat = 16,
        radius: CGFloat = 6.4,
        rig: MascotRig = .resting,
        asTemplate: Bool = true
    ) -> NSImage? {
        let contentView: AnyView = asTemplate
            ? AnyView(
                Canvas { context, _ in
                    MascotRenderer.drawTemplateSilhouette(
                        in: &context,
                        size: pointSize,
                        radius: radius,
                        designSize: pointSize,
                        zoom: 1.0,
                        rig: rig
                    )
                }
                .frame(width: pointSize, height: pointSize)
            )
            : AnyView(TitaniumMascotView(size: pointSize, radius: radius, rig: rig))

        let renderer = ImageRenderer(content: contentView)
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: pointSize, height: pointSize))
        image.isTemplate = asTemplate
        return image
    }

    @MainActor
    static func renderMenuBarTemplateImage(
        pointSize: CGFloat = 16,
        radius: CGFloat = 6.4,
        rig: MascotRig = .resting
    ) -> NSImage? {
        renderMenuBarImage(pointSize: pointSize, radius: radius, rig: rig, asTemplate: true)
    }

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        v < lo ? lo : (v > hi ? hi : v)
    }

    private static func sgnPow(_ v: Double, _ e: Double) -> Double {
        if v == 0 { return 0 }
        return (v > 0 ? 1.0 : -1.0) * pow(abs(v), e)
    }

    private static func rotPoint(
        x: Double,
        y: Double,
        z: Double,
        cyw: Double,
        syw: Double,
        cpt: Double,
        spt: Double
    ) -> (x: Double, y: Double, z: Double) {
        let x1 = x * cyw + z * syw
        let z1 = -x * syw + z * cyw
        return (
            x: x1,
            y: y * cpt + z1 * spt,
            z: -y * spt + z1 * cpt
        )
    }

    private static func superPoint(
        theta: Double,
        phi: Double,
        radius: Double
    ) -> (x: Double, y: Double, z: Double, nx: Double, ny: Double, nz: Double) {
        let cphi = sgnPow(cos(phi), 2.0 / superP)
        let sphi = sgnPow(sin(phi), 2.0 / superP)
        let cth = sgnPow(cos(theta), 2.0 / superP)
        let sth = sgnPow(sin(theta), 2.0 / superP)
        let x = radius * cphi * sth
        let y = radius * sphi
        let z = radius * cphi * cth
        return (
            x: x,
            y: y,
            z: z,
            nx: sgnPow(x, superP - 1.0),
            ny: sgnPow(y, superP - 1.0),
            nz: sgnPow(z, superP - 1.0)
        )
    }
}

/// SwiftUI view hosting the real-time Titanium Silver 3D mascot canvas at 1:1 native zoom pixels.
struct TitaniumMascotView: View {
    let size: CGFloat
    let radius: CGFloat
    let rig: MascotRig
    var palette: MascotPalette = .titanium

    @Environment(\.capiZoom) private var zoom

    var body: some View {
        let zoomedSize = (size * zoom).rounded()
        Canvas { context, _ in
            MascotRenderer.draw(
                in: &context,
                size: zoomedSize,
                radius: radius * zoom,
                designSize: size,
                zoom: zoom,
                palette: palette,
                rig: rig
            )
        }
        .frame(width: zoomedSize, height: zoomedSize)
        .allowsHitTesting(false)
    }
}
