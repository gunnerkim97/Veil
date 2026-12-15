import AppKit
import UniformTypeIdentifiers

/// File-only Services action. The supplied service pasteboard is separate
/// from the user's general clipboard. Do not open network URLs or file promises.
@MainActor final class SystemFileService: NSObject {
    private static var retained: SystemFileService?
    private let limit: Int
    private let accept: ([URL]) -> Void

    private init(limit: Int, accept: @escaping ([URL]) -> Void) {
        self.limit = limit
        self.accept = accept
    }

    static func install(limit: Int, accept: @escaping ([URL]) -> Void) {
        let provider = SystemFileService(limit: limit, accept: accept)
        retained = provider
        NSApp.servicesProvider = provider
    }

    static func files(on board: NSPasteboard, limit: Int) throws -> [URL] {
        let raw: [URL]
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly:true]) as? [URL],
           !files.isEmpty {
            raw = files
        } else if let names = board.propertyList(forType: .init("NSFilenamesPboardType")) as? [String],
                  !names.isEmpty, names.allSatisfy({$0.hasPrefix("/")}) {
            raw = names.map { URL(fileURLWithPath:$0) }
        } else {
            throw NSError(domain: "LocalFileSelection", code: 1,
                          userInfo:[NSLocalizedDescriptionKey:"Select files in Finder first."])
        }
        guard raw.count <= limit else {
            throw NSError(domain: "LocalFileSelection", code: 2, userInfo:[NSLocalizedDescriptionKey:
                limit == 1 ? "Select one file." : "Select at most \(limit) items."])
        }
        guard raw.allSatisfy({ $0.isFileURL && ($0.host ?? "").isEmpty && $0.path.hasPrefix("/") &&
            !$0.path.contains("\0") && $0.path != "/" }) else {
            throw NSError(domain:"LocalFileSelection",code:3,userInfo:[NSLocalizedDescriptionKey:"Use local files only."])
        }
        return raw
    }

    @objc(openUtilityFiles:userData:error:)
    func openUtilityFiles(_ board: NSPasteboard, userData: String?, error failure: AutoreleasingUnsafeMutablePointer<NSString?>) {
        do {
            let selection = try Self.files(on: board, limit: limit)
            accept(selection)
        } catch {
            failure.pointee = error.localizedDescription as NSString
        }
    }
}
