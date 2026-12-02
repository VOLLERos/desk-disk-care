import AppKit
import CoreServices

func registeredItems() -> [Entry] {
    guard let list = LSSharedFileListCreate(nil, kLSSharedFileListSessionLoginItems.takeUnretainedValue(), nil)?.takeRetainedValue(),
          let items = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem] else { return [] }
    return items.compactMap { item in
        guard let u = LSSharedFileListItemCopyResolvedURL(item, UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes), nil)?.takeRetainedValue() as URL? else { return nil }
        return Entry(u, 0, "登录时打开", "当前账户注册的登录项目 · 只读", home: fm.homeDirectoryForCurrentUser)
    }
}
