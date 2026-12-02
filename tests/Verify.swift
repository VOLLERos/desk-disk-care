import AppKit

@main struct Verify {
    static func yes(_ condition: Bool, _ message: String) throws {
        guard condition else { throw DiskError("FAIL " + message) }
        print("PASS " + message)
    }
    static func command(_ path: String, _ arguments: [String]) throws -> String {
        let p=Process(), out=Pipe()
        p.executableURL=URL(fileURLWithPath:path); p.arguments=arguments; p.standardOutput=out
        try p.run()
        let data=out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus==0 else { throw DiskError(path + " failed") }
        return String(decoding:data,as:UTF8.self)
    }
    static func du(_ url: URL) throws -> Int64 {
        let output=try command("/usr/bin/du",["-sk",url.path])
        return Int64(output.split(whereSeparator:\.isWhitespace)[0])!*1024
    }
    static func main() async {
        do { try await verify() }
        catch { fputs(error.localizedDescription + "\n",stderr); exit(1) }
    }
    static func verify() async throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1]).canonical
        guard root.deletingLastPathComponent().lastPathComponent=="runs", fm.fileExists(atPath:root.appendingPathComponent(".diskcare-fixture").path) else { throw DiskError("Requires generated test home") }
        let downloads=root.appendingPathComponent("Downloads"), scanner=Scanner(home:root)
        let rec=Recovery(directory:root.appendingPathComponent("Receipts"))
        let junk=try await scanner.scan(.junk,folder:downloads)
        let cache=junk.rows.first{$0.kind=="用户缓存" && $0.url.lastPathComponent=="org.example.harborsample"}!
        let log=junk.rows.first{$0.kind=="用户日志" && $0.url.lastPathComponent=="org.example.harborsample"}!
        try yes(cache.bytes == du(cache.url) && log.bytes == du(log.url),"cache and log allocated bytes match du: \(cache.bytes), \(log.bytes)")
        try yes(junk.rows.contains{$0.kind=="语言资源" && !$0.eligible && $0.url.lastPathComponent=="eo.lproj"},"nonpreferred localization listed read-only")
        let files=try await scanner.scan(.files,folder:downloads)
        try yes(Set(files.rows.map{$0.url.lastPathComponent})==["large.bin","old.log"],"100 MiB and 180-day thresholds select only the intended files")
        let duplicates=try await scanner.scan(.duplicates,folder:downloads)
        try yes(duplicates.rows.count==2 && duplicates.rows.filter(\.eligible).count==1,"one independent duplicate, one keeper; namesakes, hard links and placeholders excluded")
        let copy=duplicates.rows.first(where:\.eligible)!, group=copy.duplicate!
        let digest=try command("/usr/bin/shasum",["-a","256",copy.url.path]).split(separator:" ")[0]
        try yes(group.digest==String(digest),"digest agrees with shasum: \(digest)")
        let lens=try await scanner.scan(.lens,folder:downloads)
        let usage=lens.rows.reduce(0){$0+$1.bytes}, baseline=try du(downloads)
        try yes(usage==baseline,"fixture disk map \(usage) bytes, du \(baseline) bytes")
        try yes(lens.rows.contains { $0.url.lastPathComponent == "Harbor" && !$0.eligible && $0.note.contains("已跳过") }, "partially read directory explains its lock")
        try yes(junk.rows.contains { $0.url.lastPathComponent == "com.apple.DiskCareSample" && !$0.eligible && $0.note.contains("系统组件") }, "Apple cache is read-only")
        try yes(junk.rows.contains { $0.url.lastPathComponent == "CloudKit" && !$0.eligible && $0.note.contains("云同步") }, "provider protection uses the fixture home")
        try yes(scanner.personalFolder(for: root.appendingPathComponent("Desktop/a/b")) == "桌面" && scanner.personalFolder(for: root.appendingPathComponent("Documents-copy/a")) == nil, "personal folder warning respects path boundaries")
        let restricted = root.appendingPathComponent("Permissions/Locked")
        try fm.createDirectory(at: restricted, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: restricted.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: restricted.path) }
        let permissions = try await scanner.scan(.lens, folder: restricted.deletingLastPathComponent())
        try yes(permissions.rows.contains { $0.url.path == restricted.path && !$0.eligible && $0.note.contains("无法读取") }, "unreadable folder reports a permission reason")
        let folderEntry=lens.rows.first { $0.url.lastPathComponent=="East" }!
        let folderResult=await rec.move([folderEntry])
        try yes(folderResult.0==1 && folderResult.1.isEmpty,"selected ordinary child directory can be sent to Trash")
        guard let folderReceipt=try rec.receipts().first else { throw DiskError("Missing directory receipt") }
        // Temporarily rename the original parent within this fixture. A replacement with
        // the same name is still a different directory and must not receive the file.
        let renamed = root.appendingPathComponent("Downloads-moved")
        try fm.moveItem(at: downloads, to: renamed)
        try yes(try rec.history().first?.state == .missingParent, "missing parent retained as read-only in persisted history")
        try fm.createDirectory(at: downloads, withIntermediateDirectories: false)
        try yes(try rec.history().first?.state == .missingParent, "replacement parent rejected by inode")
        do { try rec.restore(folderReceipt); throw DiskError("restored into replacement parent") }
        catch let e as DiskError { try yes(e.message == RecoveryState.missingParent.rawValue, "restore rechecks parent status") }
        try fm.removeItem(at: downloads) // empty directory created on the preceding lines
        try fm.moveItem(at: renamed, to: downloads)
        try yes(try rec.history().first?.state == .available, "returning the original parent enables restore")
        try rec.restore(folderReceipt)
        try yes((try String(contentsOf:folderEntry.url.appendingPathComponent("same.txt")))=="east!","directory and child restored together")
        // Model an emptied bin inside the test home, using the same JSON schema as old receipts.
        let localBin = root.appendingPathComponent("fixture-bin")
        try fm.createDirectory(at: localBin, withIntermediateDirectories: false)
        let ghost = localBin.appendingPathComponent("removed.txt")
        try Data("sample".utf8).write(to: ghost)
        let missing = Receipt(id: UUID(), original: downloads.appendingPathComponent("removed.txt"), identity: Stamp(ghost)!,
                              parent: Stamp(downloads)!, bin: localBin, time: Date(), trashed: ghost, restored: false)
        let oldDirectory = root.appendingPathComponent("saved-history")
        try fm.createDirectory(at: oldDirectory, withIntermediateDirectories: false)
        try JSONEncoder().encode(missing).write(to: oldDirectory.appendingPathComponent("old.json"))
        try fm.removeItem(at: ghost)
        let reopened = Recovery(directory: oldDirectory)
        try yes(try reopened.history().first?.state == .missingTrash, "old receipt survives missing trash item after reopening")
        do { try reopened.restore(missing); throw DiskError("restored absent item") }
        catch let e as DiskError { try yes(e.message == RecoveryState.missingTrash.rawValue, "absent trash item cannot be restored") }
        let apps=try await scanner.scan(.apps,folder:downloads)
        let app=apps.rows.first{$0.kind=="应用程序"}!
        let related=apps.rows.filter{$0.kind=="应用专属文件"}
        try yes(related.count==4 && app.note.contains("1.2") && !apps.rows.contains{$0.eligible && $0.url.lastPathComponent=="org.example.shared"},"bundle/version, four exact-ID matches; shared data kept")
        let orphan = apps.rows.first{$0.kind=="疑似残留" && $0.eligible && $0.url.lastPathComponent=="org.example.removed"}!
        let batch=[app, copy, orphan] + related
        guard batch.allSatisfy({$0.url.under(root) && $0.eligible}) else {throw DiskError("Test scope")}
        let result=await rec.move(batch)
        try yes(result.1.isEmpty && result.0==batch.count,"select seven previewed fixture paths to Trash: \(result)")
        let receipts=try rec.receipts().filter { !$0.restored }
        try yes(receipts.count==batch.count && receipts.allSatisfy{r in r.trashed?.under(r.bin)==true && r.trashed.flatMap(Stamp.init)==r.identity && !fm.fileExists(atPath:r.original.path)},"all seven original paths absent and same inodes in actual macOS Trash")
        let conflict=receipts.first{$0.original==copy.url}!
        try Data("keep my replacement".utf8).write(to:copy.url)
        do { try rec.restore(conflict); throw DiskError("unsafe overwrite") } catch let e as DiskError {
            try yes(e.message.contains("同名") && (try String(contentsOf:copy.url))=="keep my replacement","restore refuses occupied destination")
        }
        try fm.moveItem(at:copy.url,to:root.appendingPathComponent("replacement-kept"))
        for r in receipts { try rec.restore(r) }
        try yes(batch.allSatisfy{Stamp($0.url)?.inode==$0.stamp?.inode} && (try rec.receipts()).allSatisfy(\.restored),"all seven restored with original inode, including re-installable application")
        _ = try command(app.url.appendingPathComponent("Contents/MacOS/HarborSample").path,[])
        try Data("file changed after preview".utf8).write(to:copy.url)
        let changed=await rec.move([copy])
        try yes(changed.0==0 && !changed.1.isEmpty && fm.fileExists(atPath:copy.url.path),"duplicate changed after preview stays in place")
        let login=try await scanner.scan(.login,folder:downloads)
        try yes(!login.rows.isEmpty && login.rows.allSatisfy { !$0.eligible }, "test login items are read-only")
        let real=Scanner(home:fm.homeDirectoryForCurrentUser.canonical)
        let live=try await real.scan(.login,folder:downloads)
        let populations=Dictionary(grouping:live.rows,by:\.kind).mapValues(\.count)
        try yes(live.rows.allSatisfy{!$0.eligible} && live.rows.count>0,"real launch inventory read-only: \(populations)")
        let df = try command("/bin/df",["-kP",fm.homeDirectoryForCurrentUser.path]).split(separator:"\n")[1].split(whereSeparator:\.isWhitespace)
        guard let volume=VolumeReading.read() else {throw DiskError("Missing volume")}
        try yes(abs(volume.free-Int64(df[3])!*1024)<16*1024*1024 && volume.total==Int64(df[1])!*1024,"menu capacity and df: free \(volume.free), total \(volume.total)")
        for path in ["/System/Library/Fonts/Supplemental","/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin","/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/macosx"] {
            let u=URL(fileURLWithPath:path)
            let survey=try await real.scan(.lens,folder:u)
            let size=survey.rows.reduce(0){$0+$1.bytes}, reference=try du(u)
            print("READ-ONLY \(path): measured=\(size), du=\(reference), difference=\(size-reference), skipped=\(survey.skipped)")
            try yes(abs(size-reference) <= max(65536, reference/100),"live folder within 1% or 64 KiB")
        }
    }
}
