import SwiftUI

/// 分件模型那只宠物的渲染：把几十层按 z 叠起来，尾巴绕尾根摆、身体跟着呼吸起伏、
/// 眼睛按状态换表情、隔几秒眨一下。
///
/// 画布是原项目定的 256×256：x=128 在身体正下方，鞋底在 y=256。
struct PetRigView: View {
    let rig: PetRig
    var mood: PetRigMood = .idle

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { context, size in
                draw(context, size: size, at: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }

    // MARK: 绘制

    private func draw(_ ctx: GraphicsContext, size: CGSize, at t: TimeInterval) {
        guard size.width > 1 else { return }
        var g = ctx
        g.scaleBy(x: size.width / 256, y: size.height / 256)

        // 呼吸：以鞋底为轴轻轻起伏，脚不动。
        let wave = CGFloat(sin(t * Double(mood.breatheRate) * 2 * .pi))
        g.translateBy(x: 0, y: 256)
        g.scaleBy(x: 1, y: 1 + wave * mood.breathe * 0.004)
        g.translateBy(x: 0, y: -256)

        let blink = blinkAmount(t)
        var faceDrawn = false

        for part in rig.parts {
            // 眼睛和嘴盖在脸上面、刘海下面：z 超过 8.2 之前把它们画掉。
            if !faceDrawn, part.z > 8.2 {
                drawFace(g, blink: blink)
                faceDrawn = true
            }
            guard let image = rig.image(part.file) else { continue }
            var layer = g
            if let turn = swing(part.id, at: t) {
                layer.translateBy(x: turn.pivot.x, y: turn.pivot.y)
                layer.rotate(by: .radians(turn.angle))
                layer.translateBy(x: -turn.pivot.x, y: -turn.pivot.y)
            }
            if part.multiply { layer.blendMode = .multiply }
            layer.draw(Image(uiImage: image), in: part.box)
        }
        if !faceDrawn { drawFace(g, blink: blink) }
    }

    /// 尾巴绕尾根摆，后发跟着轻轻晃。
    private func swing(_ id: String, at t: TimeInterval) -> (pivot: CGPoint, angle: Double)? {
        switch id {
        case "tail":
            guard let pivot = rig.pivots["tail"] else { return nil }
            let a = sin(t * Double(mood.tailRate) * 2 * .pi) * Double(mood.tailSwing)
            return (pivot, a * .pi / 180)
        case "hair_back", "hair_back_curl":
            guard let pivot = rig.pivots["neck"] else { return nil }
            let a = sin(t * 0.9) * 1.4 + sin(t * 1.7) * 0.5
            return (pivot, a * .pi / 180)
        default:
            return nil
        }
    }

    // MARK: 五官

    private func drawFace(_ g: GraphicsContext, blink: CGFloat) {
        let expression = mood.expression

        // 眨眼或者睡着：用闭眼那张。
        if blink > 0.5 || expression == "sleep" {
            sprite(g, "sleep_eyeL")
            sprite(g, "sleep_eyeR")
            sprite(g, expression == "sleep" ? "sleep_mouth" : "neutral_mouth")
            return
        }

        // 笑、受惊这类有整套表情图的，直接换。
        if let expression, rig.sprites["\(expression)_eyeL"] != nil {
            sprite(g, "\(expression)_eyeL")
            sprite(g, "\(expression)_eyeR")
            sprite(g, "\(expression)_mouth")
            return
        }

        // 普通睁眼：眼白、虹膜、高光、睫毛，一层压一层。
        for eye in ["eyeL", "eyeR"] {
            for layer in ["ball", "iris", "hl", "lash"] {
                guard let rect = rig.eyeShapes["\(eye)_\(layer)"],
                      let image = rig.image("rig/feat/\(eye)_\(layer).png") else { continue }
                g.draw(Image(uiImage: image), in: rig.box(rect))
            }
        }
        sprite(g, "neutral_mouth")
    }

    private func sprite(_ g: GraphicsContext, _ name: String) {
        guard let rect = rig.sprites[name],
              let image = rig.image("rig/feat/\(name).png") else { return }
        g.draw(Image(uiImage: image), in: rig.box(rect))
    }

    /// 每四秒多眨一下，闭 0.14 秒。
    private func blinkAmount(_ t: TimeInterval) -> CGFloat {
        let phase = t.truncatingRemainder(dividingBy: 4.2)
        return phase < 0.14 ? 1 : 0
    }
}
