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
    }

    /// 母版像素 → 画布单位。原项目用这三个数换算，照搬。
    let unitS: CGFloat
    let unitX0: CGFloat
    let unitFeet: CGFloat

    /// 骨骼锚点（画布单位）。
    let pivots: [String: CGPoint]
    /// 按 z 从小到大排好。
    let parts: [Part]
    /// 眼睛的基础层，名字如 `eyeL_ball`，矩形是母版像素。
    let eyeShapes: [String: CGRect]
    /// 表情整张图，名字如 `happy_eyeL`、`neutral_mouth`，矩形是母版像素。
    let sprites: [String: CGRect]

    private let dir: URL
    private var cache: [String: UIImage] = [:]

    private init(dir: URL, unitS: CGFloat, unitX0: CGFloat, unitFeet: CGFloat,
                 pivots: [String: CGPoint], parts: [Part],
                 eyeShapes: [String: CGRect], sprites: [String: CGRect]) {
        self.dir = dir
        self.unitS = unitS
        self.unitX0 = unitX0
        self.unitFeet = unitFeet
        self.pivots = pivots
        self.parts = parts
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
                multiply: (item["blend"] as? String) == "multiply"
            ))
        }
        guard !parts.isEmpty else { return nil }
        parts.sort { $0.z < $1.z }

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
                      eyeShapes: eyeShapes, sprites: sprites)
    }
}

/// 分件模型现在该摆什么样子。和 `Pet3DPose` 同一套状态，只是换个渲染器。
enum PetRigMood {
    case idle, thinking, working, happy, sleeping, alert
    case walk, bumpLeft, bumpRight, pat

    /// 用哪套表情：nil 表示普通睁眼。
    var expression: String? {
        switch self {
        case .happy, .pat: return "happy"
        case .sleeping: return "sleep"
        case .alert: return "surprised"
        default: return nil
        }
    }

    /// 尾巴摆的幅度（度）。
    var tailSwing: CGFloat {
        switch self {
        case .idle: return 3.5
        case .thinking: return 2
        case .working: return 5
        case .happy, .pat: return 7
        case .sleeping: return 1.2
        case .alert: return 8
        case .walk: return 6
        case .bumpLeft, .bumpRight: return 7
        }
    }

    /// 尾巴摆的速度（每秒几个来回）。
    var tailRate: CGFloat {
        switch self {
        case .idle: return 0.8
        case .thinking: return 0.6
        case .working: return 1.6
        case .happy, .pat: return 2.2
        case .sleeping: return 0.35
        case .alert: return 2.6
        case .walk: return 2.0
        case .bumpLeft, .bumpRight: return 2.4
        }
    }

    /// 呼吸起伏（画布单位的上下浮动）。
    var breathe: CGFloat {
        switch self {
        case .sleeping: return 0.9
        case .working: return 0.8
        case .happy, .pat: return 1.6
        default: return 0.6
        }
    }

    /// 呼吸快慢。
    var breatheRate: CGFloat {
        switch self {
        case .sleeping: return 0.25
        case .working: return 0.9
        case .happy, .pat: return 1.1
        default: return 0.5
        }
    }
}
