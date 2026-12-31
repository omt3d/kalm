// Usage: make_applications_alias <path>   Finder alias to /Applications.
// Finder draws an arrow badge on symlinks and plain aliases, but not on an alias
// that carries its own icon. A symlink cannot carry one.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let apps = URL(fileURLWithPath: "/Applications")
let data = try apps.bookmarkData(options: .suitableForBookmarkFile,
                                 includingResourceValuesForKeys: nil, relativeTo: nil)
try URL.writeBookmarkData(data, to: out)
guard NSWorkspace.shared.setIcon(NSWorkspace.shared.icon(forFile: apps.path), forFile: out.path),
      try URL(resolvingAliasFileAt: out).path == apps.path
else {
    print("Could not make the Applications alias.")
    exit(1)
}
