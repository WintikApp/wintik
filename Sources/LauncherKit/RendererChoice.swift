import Foundation

public enum RendererChoice {
    /// Turns "Automatic" into a concrete translator by looking at what the game links against.
    public static func resolve(_ wanted: Renderer, program: URL?, hasD3DMetal: Bool) -> Renderer {
        switch wanted {
        case .d3dmetal: return hasD3DMetal ? .d3dmetal : .dxmt
        case .auto: break
        default: return wanted
        }
        guard let program, needsD3D12(program) else { return .dxmt }
        return hasD3DMetal ? .d3dmetal : .wine
    }

    static func needsD3D12(_ program: URL) -> Bool {
        let imports = PEFile(url: program)?.imports ?? []
        return imports.contains("d3d12.dll") && !imports.contains("d3d11.dll")
    }
}
