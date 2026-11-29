import SwiftUI

/// 分件模型那只宠物的渲染。
///
/// 几十层透明图按 z 叠起来，每层挂在一根骨上：整只绕鞋底转、上身绕腰、头绕颈、手绕肩、
/// 两腿绕胯交替迈、尾巴和呆毛各自摆。骨的位置按原项目的 256×256 画布算
/// （x=128 在身体正下方，鞋底在 y=256）。
///
/// 每帧先从状态算出目标姿态，过一遍弹簧，再逐层画。弹簧是为了切状态时不跳：
/// 从「干活」切回「待机」，手是慢慢放下来的，不是瞬间归位。
struct PetRigView: View {
    let rig: PetRig
    var mood: PetRigMood = .idle
    /// 朝哪边走：1 往右，-1 往左。她是 3/4 侧身朝右画的，往左走要整只镜像过去，
    /// 不然腿还在朝右迈，看着像倒着走。
    var facing: CGFloat = 1

    /// 弹簧的状态要跨帧留着，所以是引用类型；在绘制里推进它不算改 SwiftUI 状态。
    @State private var springs = PetSprings()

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
        // 转身：绕身体中线镜像。整只翻过去，脸、头发、腿全都跟着，就是转了个身。
        if facing < 0 {
            g.translateBy(x: 128, y: 0)
            g.scaleBy(x: -1, y: 1)
            g.translateBy(x: -128, y: 0)
        }

        let dt = springs.advance(t)
        let pose = settled(mood.pose(at: t), dt: dt)

        // 整只的变换：绕鞋底中点转身、压扁拉长（脚不许离地），再上下挪。
        g.translateBy(x: 128, y: 256)
        g.rotate(by: .degrees(pose.bodyRot))
        g.scaleBy(x: pose.bodySX, y: pose.bodySY)
        g.translateBy(x: -128, y: -256)
        if pose.bodyDY != 0 { g.translateBy(x: 0, y: pose.bodyDY) }

        let blink = blinkAmount(t)
        var faceDrawn = false

        // 坐下时整套下半身换成素材里那张坐姿图（盘腿），站姿的裙子、腿、裙影都收起来。
        let sitting = pose.sit > 0.5
        for part in rig.parts {
            if sitting {
                if !part.sitOnly, Self.lowerBody.contains(part.id) { continue }
            } else if part.sitOnly {
                continue
            }
            // 眼睛和嘴盖在脸上面、刘海下面：z 超过 8.2 之前把它们画掉。
            if !faceDrawn, part.z > 8.2 {
                drawFace(headLayer(g, pose), pose: pose, blink: blink, at: t)
                faceDrawn = true
            }
            guard let image = rig.image(part.file) else { continue }
            var layer = g
            for bone in rig.chains[part.parent ?? ""] ?? [] {
                apply(bone, to: &layer, pose: pose)
            }
            if part.multiply { layer.blendMode = .multiply }
            // 腿要铰链式地转：整张转会把大腿根甩出裙子。
            if part.id == "leg_front" {
                hinged(image, part.box, angle: pose.legFront, lift: pose.legFrontLift,
                       pivot: rig.bones["legFront"]?.pivot, into: layer)
            } else if part.id == "leg_back" {
                hinged(image, part.box, angle: pose.legBack, lift: pose.legBackLift,
                       pivot: rig.bones["legBack"]?.pivot, into: layer)
            } else {
                layer.draw(Image(uiImage: image), in: part.box)
            }
        }
        if !faceDrawn { drawFace(headLayer(g, pose), pose: pose, blink: blink, at: t) }
    }

    /// 把一根骨的作用叠到这一层上。整只的变换在 `draw` 里已经做过了，这里跳过 `body`。
    private func apply(_ bone: PetRig.Bone, to g: inout GraphicsContext, pose: PetRigPose) {
        guard let pivot = bone.pivot else { return }
        let angle: CGFloat
        switch bone.name {
        case "body": return
        case "waist": angle = pose.waistRot
        case "neck": angle = pose.neckRot
        case "armNear": angle = pose.armNear
        case "armFar": angle = pose.armFar
        // 腿不整张转，走 `hinged`：绕胯转会把裙子里那截大腿根甩出来。
        case "legFront", "legBack": return
        case "tail": angle = pose.tail
        case "ahoge": angle = pose.ahoge
        case "finNear": angle = pose.finNear
        case "finFar": angle = pose.finFar
        case "hairSway": angle = pose.hairSway
        case "bangsSway": angle = pose.bangsSway
        default: return
        }
        if angle != 0 {
            g.translateBy(x: pivot.x, y: pivot.y)
            g.rotate(by: .degrees(angle))
            g.translateBy(x: -pivot.x, y: -pivot.y)
        }
    }

    /// 头部那几层（脸、刘海、发饰）跟着颈子走，五官要画在同一个坐标系里。
    private func headLayer(_ g: GraphicsContext, _ pose: PetRigPose) -> GraphicsContext {
        var layer = g
        for bone in rig.chains["headMid"] ?? [] {
            apply(bone, to: &layer, pose: pose)
        }
        return layer
    }

    /// 腿像铰链一样摆：横着切几条，每条按离胯多远决定跟转多少，整条平移。
    ///
    /// 直接整张绕胯转，裙子里那截大腿根会转到裙摆外面，看着像腿从裙子上长出来。
    /// 原项目用网格变形解决，这里用横条近似——角度只有十几度，看不出是切开的。
    private func hinged(_ image: UIImage, _ box: CGRect, angle: CGFloat, lift: CGFloat,
                        pivot: CGPoint?, into g: GraphicsContext) {
        let motion = CGSize(width: 0, height: lift)
        guard let pivot, abs(angle) > 0.05 || abs(lift) > 0.05 else {
            g.draw(Image(uiImage: image), in: box)
            return
        }
        let rows = 10
        let band = box.height / CGFloat(rows)
        let rad = angle * .pi / 180
        for i in 0..<rows {
            let y = box.minY + band * (CGFloat(i) + 0.5)
            // 胯上 6 到胯下 14 之间渐入：裙子盖着的那截不跟，露出来的小腿和鞋完全跟。
            let share = smoothstep(pivot.y - 6, pivot.y + 14, y)
            let dy = y - pivot.y
            let a = rad * share
            let shift = CGSize(width: -dy * sin(a),
                               height: dy * (cos(a) - 1) + motion.height * share)
            var layer = g
            // 先按原坐标裁出一条，再平移着画整张：条带不动，里面的图动了。
            layer.clip(to: Path(CGRect(x: box.minX, y: y - band / 2, width: box.width, height: band + 0.5)))
            layer.translateBy(x: shift.width, y: shift.height)
            layer.draw(Image(uiImage: image), in: box)
        }
    }

    private func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
        guard b > a else { return x >= b ? 1 : 0 }
        let k = min(max((x - a) / (b - a), 0), 1)
        return k * k * (3 - 2 * k)
    }

    // MARK: 五官

    private func drawFace(_ g: GraphicsContext, pose: PetRigPose, blink: CGFloat, at t: TimeInterval) {
        let expression = mood.expression
        let look = CGSize(width: pose.eyeX, height: pose.eyeY)

        // 脸红先铺在脸皮上，眼睛和嘴压在上面。
        if pose.blush > 0.02 { blush(g, pose.blush) }

        // 眨眼或者睡着：用闭眼那张。
        if blink > 0.5 || expression == "sleep" {
            sprite(g, "sleep_eyeL", offset: look)
            sprite(g, "sleep_eyeR", offset: look)
            sprite(g, expression == "sleep" ? "sleep_mouth" : "neutral_mouth")
            return
        }

        // 笑、受惊这类有整套表情图的，直接换。
        if let expression, rig.sprites["\(expression)_eyeL"] != nil {
            sprite(g, "\(expression)_eyeL", offset: look)
            sprite(g, "\(expression)_eyeR", offset: look)
            sprite(g, "\(expression)_mouth")
            return
        }

        // 普通睁眼：眼白、虹膜、高光、睫毛，一层压一层。眼珠跟着 `look` 挪一点。
        for eye in ["eyeL", "eyeR"] {
            for layer in ["ball", "iris", "hl", "lash"] {
                guard let rect = rig.eyeShapes["\(eye)_\(layer)"],
                      let image = rig.image("rig/feat/\(eye)_\(layer).png") else { continue }
                var box = rig.box(rect)
                if layer != "lash" {
                    box.origin.x += look.width * 0.8
                    box.origin.y += look.height * 0.8
                }
                // 眼睛里的高光会闪：开心、被夸的时候亮一下，两只眼错开相位。
                if layer == "hl", pose.glint > 0 {
                    var sparkle = g
                    let phase = eye == "eyeR" ? 1.7 : 0
                    sparkle.opacity = 0.4 + 0.6 * abs(sin(t * 5.5 + phase))
                    sparkle.draw(Image(uiImage: image), in: box)
                } else {
                    g.draw(Image(uiImage: image), in: box)
                }
            }
        }
        sprite(g, "neutral_mouth")
    }

    /// 脸颊的红：两团椭圆的径向渐变，压在脸皮上。
    ///
    /// 位置照原项目那两张脸红图在母版里的坐标（左脸大一点、右脸因为侧身小而扁）。
    private func blush(_ g: GraphicsContext, _ strength: CGFloat) {
        for (mx, my, rx, ry) in [(618.0, 770.0, 40.0, 20.0), (852.0, 762.0, 22.0, 15.0)] {
            let centre = CGPoint(x: rig.u(mx), y: rig.v(my))
            let radius = rx * rig.unitS
            let squash = ry / rx
            var layer = g
            // 绕脸的中心压扁，得到一个椭圆；渐变跟着一起压。
            layer.translateBy(x: centre.x, y: centre.y)
            layer.scaleBy(x: 1, y: squash)
            layer.translateBy(x: -centre.x, y: -centre.y)
            let colour = Color(red: 1, green: 0.47, blue: 0.55)
            layer.fill(
                Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                       width: radius * 2, height: radius * 2)),
                with: .radialGradient(
                    Gradient(colors: [colour.opacity(0.55 * strength), colour.opacity(0)]),
                    center: centre, startRadius: 0, endRadius: radius))
        }
    }

    private func sprite(_ g: GraphicsContext, _ name: String, offset: CGSize = .zero) {
        guard let rect = rig.sprites[name],
              let image = rig.image("rig/feat/\(name).png") else { return }
        var box = rig.box(rect)
        box.origin.x += offset.width
        box.origin.y += offset.height
        g.draw(Image(uiImage: image), in: box)
    }

    /// 站着那套下半身：坐下时这些要收起来，换成素材里的坐姿图。
    private static let lowerBody: Set<String> = [
        "skirt", "skirt_shadow", "waist_bow_front", "leg_front", "leg_back",
    ]

    /// 每四秒多眨一下，闭 0.14 秒。
    private func blinkAmount(_ t: TimeInterval) -> CGFloat {
        let phase = t.truncatingRemainder(dividingBy: 4.2)
        return phase < 0.14 ? 1 : 0
    }

    // MARK: 弹簧

    /// 把目标姿态过一遍弹簧：动作会短暂慢半拍再跟上，切状态时不会硬跳。
    private func settled(_ target: PetRigPose, dt: CGFloat) -> PetRigPose {
        var p = target
        func spring(_ key: String, _ value: CGFloat) -> CGFloat {
            springs.value(key, target: value, dt: dt)
        }
        p.bodyRot = spring("bodyRot", target.bodyRot)
        p.waistRot = spring("waistRot", target.waistRot)
        p.neckRot = spring("neckRot", target.neckRot)
        p.neckDY = spring("neckDY", target.neckDY)
        p.armNear = spring("armNear", target.armNear)
        p.armFar = spring("armFar", target.armFar)
        p.legFront = spring("legFront", target.legFront)
        p.legBack = spring("legBack", target.legBack)
        p.legFrontLift = spring("legFrontLift", target.legFrontLift)
        p.legBackLift = spring("legBackLift", target.legBackLift)
        p.tail = spring("tail", target.tail)
        p.ahoge = spring("ahoge", target.ahoge)
        p.finNear = spring("finNear", target.finNear)
        p.finFar = spring("finFar", target.finFar)
        p.hairSway = spring("hairSway", target.hairSway)
        p.bangsSway = spring("bangsSway", target.bangsSway)
        // 上下颠、呼吸缩放、眼珠这些是快动作，弹一下就迟钝了，直接用目标值。
        return p
    }
}

/// 每帧推进一步的弹簧，一个姿态参数一个。
private final class PetSprings {
    private var last: TimeInterval = 0
    private var values: [String: (x: CGFloat, dx: CGFloat)] = [:]

    /// 这一帧过了多久；同一帧被画两次时是 0，弹簧不动。
    func advance(_ t: TimeInterval) -> CGFloat {
        let dt = last == 0 ? 1.0 / 30 : min(max(CGFloat(t - last), 0), 0.08)
        last = t
        return dt
    }

    /// 往 `target` 走一步。系数选得偏硬：跟手，但过冲只有一点点。
    func value(_ key: String, target: CGFloat, dt: CGFloat) -> CGFloat {
        var s = values[key] ?? (0, 0)
        guard dt > 0 else { return s.x }
        s.dx += ((target - s.x) * 130 - s.dx * 24) * dt
        s.x += s.dx * dt
        values[key] = s
        return s.x
    }
}
