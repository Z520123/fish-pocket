import SwiftUI

/// 分件模型的宠物：一只角色拆成几十层透明图（脸、刘海、后发、尾巴、裙子…），
/// 按 `model.json` 叠起来，每帧按状态给各层算变换。
///
/// 素材不在仓库里（那套素材是 AGPL 的，塞进这个仓库会把整包拖下水），
/// 由用户导入的宠物包带着：包目录下的 `rig/model.json`、`rig/tex/*.png`、`rig/feat/*.png`。
final class PetRig {
    struct Part {
        let id: String
        /// 相对包目录的路径。
        let file: String
        let z: CGFloat
        /// 在 256×256 画布上的框。
        let box: CGRect
        let multiply: Bool
        /// 挂在哪根骨上（`model.json` 的 `parent`）。
        let parent: String?
    }

    /// 一根骨：绕 `pivot` 转，跟着 `parent` 一起动。
    ///
    /// 原项目里有两类：绕锚点旋转的 `rot`，和按网格变形的 `warp`。这里只做旋转那类，
    /// `warp` 那类（长发的下半截、刘海、裙摆、腿部铰链）传成没有锚点的骨，只接父链。
    struct Bone {
        let name: String
        let parent: String?
        /// 绕它转的锚点（画布单位）；空表示这层不单独转。
        let pivot: CGPoint?
    }

    /// 母版像素 → 画布单位。原项目用这三个数换算，照搬。
    let unitS: CGFloat
    let unitX0: CGFloat
    let unitFeet: CGFloat

    /// 骨骼锚点（画布单位）。
    let pivots: [String: CGPoint]
    /// 按 z 从小到大排好。
    let parts: [Part]
    /// 全部骨骼，按名字查。
    let bones: [String: Bone]
    /// 每层从根到它自己那根骨的链，建好后不再算。
    let chains: [String: [Bone]]
    /// 眼睛的基础层，名字如 `eyeL_ball`，矩形是母版像素。
    let eyeShapes: [String: CGRect]
    /// 表情整张图，名字如 `happy_eyeL`、`neutral_mouth`，矩形是母版像素。
    let sprites: [String: CGRect]

    private let dir: URL
    private var cache: [String: UIImage] = [:]

    private init(dir: URL, unitS: CGFloat, unitX0: CGFloat, unitFeet: CGFloat,
                 pivots: [String: CGPoint], parts: [Part],
                 bones: [String: Bone], chains: [String: [Bone]],
                 eyeShapes: [String: CGRect], sprites: [String: CGRect]) {
        self.dir = dir
        self.unitS = unitS
        self.unitX0 = unitX0
        self.unitFeet = unitFeet
        self.pivots = pivots
        self.parts = parts
        self.bones = bones
        self.chains = chains
        self.eyeShapes = eyeShapes
        self.sprites = sprites
    }

    func image(_ file: String) -> UIImage? {
        if let hit = cache[file] { return hit }
        let url = dir.appendingPathComponent(file)
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache[file] = img
        return img
    }

    /// 母版像素的横坐标 → 画布。
    func u(_ x: CGFloat) -> CGFloat { 128 + (x - unitX0) * unitS }
    /// 母版像素的纵坐标（向下）→ 画布。
    func v(_ y: CGFloat) -> CGFloat { 256 - (unitFeet - y) * unitS }
    /// 母版像素矩形 → 画布矩形。
    func box(_ r: CGRect) -> CGRect {
        CGRect(x: u(r.minX), y: v(r.minY), width: r.width * unitS, height: r.height * unitS)
    }

    // MARK: 读包

    /// 包目录下有 `rig/model.json` 才是分件模型。
    static func load(packDir: URL) -> PetRig? {
        let modelURL = packDir.appendingPathComponent("rig/model.json")
        guard let data = try? Data(contentsOf: modelURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        let units = root["units"] as? [String: Any] ?? [:]
        let s = CGFloat(units["S"] as? Double ?? 0.19)
        let x0 = CGFloat(units["X0"] as? Double ?? 650)
        let feet = CGFloat(units["FEET"] as? Double ?? 1363)

        var pivots: [String: CGPoint] = [:]
        for (name, value) in (root["pivots"] as? [String: Any] ?? [:]) {
            guard let a = value as? [Double], a.count >= 2 else { continue }
            pivots[name] = CGPoint(x: a[0], y: a[1])
        }

        var parts: [Part] = []
        // 每层挂在哪根骨上；坐姿那套不画，但它和站姿共用同一批骨，先照收。
        var parentOf: [String: String] = [:]
        var names: Set<String> = ["body"]
        for item in (root["parts"] as? [[String: Any]] ?? []) {
            guard let id = item["id"] as? String else { continue }
            names.insert(id)
            if let p = item["parent"] as? String {
                parentOf[id] = p
                names.insert(p)
            }
        }
        // 原项目把上身那层从 body 挪到 waist，不然鞠躬时胸口会和裙子分开。
        parentOf["torso_up"] = "waist"

        for item in (root["parts"] as? [[String: Any]] ?? []) {
            guard let id = item["id"] as? String,
                  let b = item["box"] as? [Double], b.count >= 4 else { continue }
            // 坐姿那套下半身（id 带 _sit）是另一个姿势用的，站着的时候不画，否则会多出一截。
            guard !id.contains("_sit") else { continue }
            let tex = item["tex"] as? String ?? id
            // `src` 是相对包目录的路径（如 tex/skirt_shadow.png）；贴图统一在 rig/ 下。
            let file = (item["src"] as? String).map { "rig/" + $0 } ?? "rig/tex/\(tex).png"
            parts.append(Part(
                id: id,
                file: file,
                z: CGFloat(item["z"] as? Double ?? 0),
                box: CGRect(x: b[0], y: b[1], width: b[2], height: b[3]),
                multiply: (item["blend"] as? String) == "multiply",
                parent: parentOf[id] ?? (id.contains("hair_front") || id == "sidelocks" || id == "bangs"
                                        ? "bangsSway" : nil)
            ))
        }
        guard !parts.isEmpty else { return nil }
        parts.sort { $0.z < $1.z }

        // 原项目的网格变形层，这里按它最近的那根旋转骨近似：长发的下半截跟着颈子、裙摆跟着腰。
        let pivotVia: [String: String] = [
            "hairSway": "neck", "bangsSway": "neck",
            "skirt": "waist", "skirtSit": "waist", "tailBend": "tail",
            "headBack": "neck", "headMid": "neck", "headFeat": "neck", "headFront": "neck",
            "creases": "neck", "brow0": "neck", "brow1": "neck",
            "browBend0": "neck", "browBend1": "neck", "browOver0": "neck", "browOver1": "neck",
        ]
        var bones: [String: Bone] = [:]
        for name in names {
            let own = pivots[name]
            let pivot = own ?? pivotVia[name].flatMap { pivots[$0] }
            bones[name] = Bone(name: name, parent: parentOf[name], pivot: pivot)
        }

        /// 从根到叶的一串骨；最多走十层，免得包里的父链绕成圈时转不出来。
        func chain(to name: String?) -> [Bone] {
            var out: [Bone] = []
            var cur = name
            var hops = 0
            while let n = cur, let bone = bones[n], hops < 10 {
                out.insert(bone, at: 0)
                cur = bone.parent
                hops += 1
            }
            return out
        }
        var chains: [String: [Bone]] = [:]
        for part in parts where part.parent != nil {
            if chains[part.parent!] == nil { chains[part.parent!] = chain(to: part.parent) }
        }

        var eyeShapes: [String: CGRect] = [:]
        var sprites: [String: CGRect] = [:]
        if let feat = root["feat"] as? [String: Any] {
            for (eye, raw) in (feat["eyes"] as? [String: Any] ?? [:]) {
                guard let layers = raw as? [String: Any] else { continue }
                for (layer, r) in layers {
                    guard let a = r as? [Double], a.count >= 4 else { continue }
                    eyeShapes["\(eye)_\(layer)"] = CGRect(
                        x: a[0], y: a[1], width: a[2] - a[0], height: a[3] - a[1])
                }
            }
            for (name, r) in (feat["sprites"] as? [String: Any] ?? [:]) {
                guard let a = r as? [Double], a.count >= 4 else { continue }
                sprites[name] = CGRect(
                    x: a[0], y: a[1], width: a[2] - a[0], height: a[3] - a[1])
            }
        }

        return PetRig(dir: packDir, unitS: s, unitX0: x0, unitFeet: feet,
                      pivots: pivots, parts: parts,
                      bones: bones, chains: chains,
                      eyeShapes: eyeShapes, sprites: sprites)
    }
}


/// 这一帧她该摆成什么样：角度都按度算，位移和缩放按 256 画布的单位。
///
/// 数值照原项目 `figure.js` 那套（她的身体在网页版里就是这么动的），只是把网格变形
/// 换成绕骨旋转。
struct PetRigPose {
    /// 整只绕鞋底转多少度，往右倒为正。
    var bodyRot: CGFloat = 0
    /// 整只上下挪多少（负数往上）。
    var bodyDY: CGFloat = 0
    var bodySX: CGFloat = 1
    var bodySY: CGFloat = 1
    /// 上身绕腰转。
    var waistRot: CGFloat = 0
    /// 头绕颈转。
    var neckRot: CGFloat = 0
    var neckDY: CGFloat = 0
    /// 两只手绕肩，往前抬为正。
    var armNear: CGFloat = 4
    var armFar: CGFloat = -2
    /// 两条腿绕胯（前腿是离我们最近那条）。
    var legFront: CGFloat = 0
    var legBack: CGFloat = 0
    /// 抬脚（负数往上）。
    var legFrontLift: CGFloat = 0
    var legBackLift: CGFloat = 0
    /// 尾巴、呆毛、两片鳍。
    var tail: CGFloat = 0
    var ahoge: CGFloat = 0
    var finNear: CGFloat = 0
    var finFar: CGFloat = 0
    /// 后发和刘海跟着甩。
    var hairSway: CGFloat = 0
    var bangsSway: CGFloat = 0
    /// 眼珠往哪看（画布单位，负数往左／往上）。
    var eyeX: CGFloat = 0
    var eyeY: CGFloat = 0
}

/// 分件模型现在该摆什么样子。和 `Pet3DPose` 同一套状态，只是换个渲染器。
enum PetRigMood: Equatable {
    case idle, thinking, working, happy, sleeping, alert
    case walk, bumpLeft, bumpRight, pat

    /// 用哪套表情：nil 表示普通睁眼。
    var expression: String? {
        switch self {
        case .happy, .pat: return "happy"
        case .sleeping: return "sleep"
        case .alert, .bumpLeft, .bumpRight: return "surprised"
        default: return nil
        }
    }

    /// 这一帧的姿势。带点摆动的都在这里按时间算，交给渲染器做弹簧过渡。
    func pose(at t: TimeInterval) -> PetRigPose {
        var p = PetRigPose()
        switch self {
        case .idle:
            let sway = wave(t, 0.9, 1)
            p.bodyRot = -sway * 1.4
            p.waistRot = sway * 1.6
            p.neckRot = sway * 1.8 + wave(t, 1.6, 0.8)
            p.armNear = 4 + sway * 1.8
            p.armFar = -2 - wave(t, 0.9, 1.8, 1)
            p.tail = wave(t, 1.3, 3) + wave(t, 4.2, 3.5)
            p.ahoge = wave(t, 2.1, 4) + wave(t, 0.9, 9)
            p.finNear = wave(t, 1.4, 1.5)
            p.finFar = -wave(t, 1.4, 1.2)
            p.hairSway = sway * 1.2
            p.bangsSway = sway * 0.8
            p.bodySY = 1 - wave(t, 0.5, 0.006)

        case .thinking:
            // 头歪着、眼睛往上瞟，手收在身侧轻轻动。
            let slow = wave(t, 0.7, 1)
            p.bodyRot = -slow
            p.waistRot = 2.5 + slow
            p.neckRot = -8 + wave(t, 0.9, 1.5)
            p.eyeY = -2.4
            p.eyeX = 1.6
            p.armNear = 4 + wave(t, 0.8, 5)
            p.armFar = -3 - wave(t, 0.8, 4, 1)
            p.tail = wave(t, 1.1, 4)
            p.ahoge = wave(t, 1.5, 6) + 4
            p.finNear = 2 + wave(t, 1.2, 2)
            p.finFar = -1.5 - wave(t, 1.2, 1.5)
            p.hairSway = slow * 1.5

        case .working:
            // 手在键盘上敲，肩跟着一起动，头低着看屏幕。
            let beat = wave(t, 9, 1)
            p.armNear = 4 + beat * 13
            p.armFar = -2 - wave(t, 9, 11, 0.5)
            p.bodyDY = -abs(beat) * 1.6
            p.waistRot = 3.5
            p.neckRot = 5 + beat * 0.8
            p.neckDY = 0.6
            p.tail = wave(t, 6, 5.5)
            p.ahoge = wave(t, 3.2, 7)
            p.finNear = 3 + wave(t, 5, 2.5)
            p.finFar = -2 - wave(t, 5, 2)
            p.hairSway = wave(t, 1.8, 1.5)
            p.bangsSway = wave(t, 3, 0.8)

        case .happy:
            // 原地蹦：上去的时候拉长一点，落地压一下。
            let hop = abs(wave(t, 3.2, 1))
            p.bodyDY = -hop * 7
            p.bodySY = 1 + (1 - hop) * 0.03 - hop * 0.018
            p.bodySX = 1 - (1 - hop) * 0.015
            p.bodyRot = wave(t, 3.2, 2)
            p.armNear = 22 + wave(t, 8, 5)
            p.armFar = -18 - wave(t, 8, 4)
            p.neckRot = -4 + wave(t, 6.4, 3)
            p.tail = wave(t, 8, 11)
            p.ahoge = wave(t, 5, 8) - 8
            p.finNear = 9 + wave(t, 7, 3)
            p.finFar = -7 - wave(t, 7, 3)
            p.hairSway = wave(t, 3.2, 2)

        case .sleeping:
            let breath = wave(t, 1.7, 1)
            p.bodySY = 1 - breath * 0.012
            p.bodySX = 1 + breath * 0.004
            p.neckRot = 9 + breath * 0.8
            p.neckDY = 2.5
            p.armNear = 1
            p.armFar = -1
            p.tail = wave(t, 0.5, 1.5)
            p.ahoge = 15 + wave(t, 0.6, 2.5)
            p.finNear = -8
            p.finFar = 7
            p.hairSway = wave(t, 0.5, 0.8)

        case .alert:
            // 一惊：弹一下，呆毛竖起来，鳍张开。
            let jitter = wave(t, 12, 1)
            p.bodyDY = -3 + jitter * 1.2
            p.bodyRot = jitter * 1.2
            p.armNear = 18 + jitter * 3
            p.armFar = -14 - jitter * 3
            p.neckRot = -3 + jitter * 1.5
            p.ahoge = -16 + wave(t, 14, 4)
            p.finNear = 12
            p.finFar = -10
            p.tail = wave(t, 10, 7)

        case .walk:
            // 两条腿交替迈，手反着摆，身子上下颠。
            let step = wave(t, 8, 1)
            p.legFront = step * 13
            p.legBack = -step * 13
            p.legFrontLift = -max(0, step) * 4
            p.legBackLift = -max(0, -step) * 4
            p.armNear = 4 - step * 12
            p.armFar = -2 + step * 10
            p.bodyDY = -abs(step) * 2.6
            p.bodyRot = step * 1.6
            p.waistRot = 2
            p.neckRot = -step * 1.5
            p.tail = wave(t, 6, 5.5)
            p.ahoge = wave(t, 4, 7) + 2
            p.finNear = wave(t, 4, 3)
            p.finFar = -wave(t, 4, 2.5)
            p.hairSway = step * 1.6
            p.bangsSway = step * 0.9

        case .bumpLeft, .bumpRight:
            // 撞到边：整只朝那一边倒，手挥起来。
            let dir: CGFloat = self == .bumpLeft ? -1 : 1
            p.bodyRot = dir * 11
            p.bodyDY = -2
            p.armNear = 26 + wave(t, 8, 6)
            p.armFar = -22 - wave(t, 8, 5)
            p.neckRot = dir * 5
            p.tail = wave(t, 9, 7)
            p.ahoge = dir * -8 + wave(t, 10, 4)
            p.finNear = 10
            p.finFar = -8
            p.eyeX = dir * 2.5

        case .pat:
            // 被摸头：缩一下脖子，呆毛弹，尾巴甩。
            p.bodyDY = 1.2
            p.neckDY = 2
            p.neckRot = -3
            p.armNear = 10
            p.armFar = -8
            p.ahoge = -10 + wave(t, 14, 6)
            p.tail = wave(t, 9, 8)
            p.finNear = 8
            p.finFar = -6
            p.hairSway = 1.5
        }
        return p
    }

    private func wave(_ t: TimeInterval, _ rate: CGFloat, _ amp: CGFloat, _ phase: CGFloat = 0) -> CGFloat {
        CGFloat(sin(t * Double(rate) + Double(phase))) * amp
    }
}
