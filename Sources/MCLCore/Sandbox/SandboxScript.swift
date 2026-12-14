import Foundation

/// The app sandbox refuses to execute a file that is not part of the system or of the app (a plugin in the data
/// folder, a script the user picked), but it lets a system interpreter run one. So in the sandboxed build a script is
/// started as its interpreter with the script as an argument, as the kernel would do from the `#!` line. Compiled
/// plugin programs cannot run there.
public enum SandboxScript {

    /// What to start for `executable` with `arguments`. Outside the sandbox, for a system program and for a compiled
    /// one: unchanged. A script: the interpreter of its `#!` line (`/usr/bin/env name` → `name` from the system
    /// folders); without a `#!` line `/bin/sh`, as for the event plugins outside the sandbox.
    public static func command(executable: String, arguments: [String],
                               features: PlatformFeatures = .current) -> (executable: String, arguments: [String]) {
        let unchanged = (executable: executable, arguments: arguments)
        guard features.isSandboxed, executable.contains("/"), !isSystem(executable),
              let head = head(of: executable), !isMachO(head) else { return unchanged }
        guard head.starts(with: [0x23, 0x21]) else { return ("/bin/sh", [executable] + arguments) }
        let line: String = String(decoding: head.dropFirst(2).prefix { $0 != 0x0A && $0 != 0x0D }, as: UTF8.self)
        var words: [String] = line.split { $0 == " " || $0 == "\t" }.map(String.init)
        guard !words.isEmpty else { return ("/bin/sh", [executable] + arguments) }
        var interpreter: String = words.removeFirst()
        if interpreter == "/usr/bin/env", let name = words.first {
            words.removeFirst()
            interpreter = systemProgram(name) ?? name
        }
        return (interpreter, words + [executable] + arguments)
    }

    /// Whether `path` may be started. In the sandbox `access(X_OK)` refuses every file outside the system and the
    /// app, so the file's execute bits decide there.
    public static func isExecutable(_ path: String, features: PlatformFeatures = .current) -> Bool {
        guard features.isSandboxed, !isSystem(path) else { return access(path, X_OK) == 0 }
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & 0o111 != 0
    }

    private static func isSystem(_ path: String) -> Bool {
        ["/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/System/"].contains { path.hasPrefix($0) }
    }

    private static func systemProgram(_ name: String) -> String? {
        ["/bin/", "/usr/bin/"].map { $0 + name }.first { access($0, X_OK) == 0 }
    }

    private static func head(of path: String) -> [UInt8]? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 256)).map { Array($0) } ?? []
    }

    /// Mach-O (thin or universal), either byte order.
    private static func isMachO(_ head: [UInt8]) -> Bool {
        guard head.count >= 4 else { return false }
        let magic: UInt32 = head.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
        return [0xFEED_FACE, 0xFEED_FACF, 0xCEFA_EDFE, 0xCFFA_EDFE, 0xCAFE_BABE, 0xCAFE_BABF].contains(magic)
    }
}
