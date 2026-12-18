// Prints the window ID of the largest on-screen window owned by a process. Used by screenshots.sh.
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly],kCGNullWindowID) as! [[String:Any]]
let windows = list.filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid }.compactMap { w -> (Int,Double)? in
    guard let b = w[kCGWindowBounds as String] as? [String:Double], let id = w[kCGWindowNumber as String] as? Int else { return nil }
    return (id, b["Width"]! * b["Height"]!)
}
if let best = windows.max(by:{ $0.1 < $1.1 }) { print(best.0) } else { exit(1) }
