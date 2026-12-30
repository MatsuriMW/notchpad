import XCTest
@testable import NotchPad
@testable import NotchPadCore

@MainActor
private final class PartialFailXBackend: XPostBackend {
    var verifyResult: Result<XVerifiedUser, BackendError> = .success(
        XVerifiedUser(id: "u1", name: "Test", username: "testuser")
    )
    var postResult: Result<[XPostedTweet], XPostFailure> = .success([])

    func verifyAccount(credentials: XOAuth1Credentials) async -> Result<XVerifiedUser, BackendError> {
        verifyResult
    }

    func postThread(
        posts: [XThreadPostDraft],
        credentials: XOAuth1Credentials,
        username: String?
    ) async -> Result<[XPostedTweet], XPostFailure> {
        postResult
    }
}

@MainActor
final class ThreadComposerStateTests: XCTestCase {
    private func makeIsolatedState(backend: XPostBackend) -> (ThreadComposerState, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-thread-tests-\(UUID().uuidString)", isDirectory: true)
        let state = ThreadComposerState(
            backend: backend,
            demo: false,
            draftFileURL: dir.appendingPathComponent("thread-draft.json"),
            mediaDirectory: dir.appendingPathComponent("thread-media", isDirectory: true)
        )
        return (state, dir)
    }

    func testPartialThreadFailurePreservesUnsentPostsAndRecordsPostedURLs() async {
        let backend = PartialFailXBackend()
        let first = XThreadPostDraft(text: "First post")
        let second = XThreadPostDraft(text: "Second post")
        let third = XThreadPostDraft(text: "Third post")
        let postedFirst = XPostedTweet(id: "1001", text: first.text, username: "testuser")
        backend.postResult = .failure(XPostFailure(message: "rate limited on #2", partialPosted: [postedFirst]))

        let (state, dir) = makeIsolatedState(backend: backend)
        defer { try? FileManager.default.removeItem(at: dir) }
        state.posts = [first, second, third]
        let account = XAccountProfile(id: "acct-partial-test", name: "Test", handle: "testuser")
        let spec = TabSpec(type: .thread, title: "X", xAccounts: [account], defaultXAccountID: account.id)
        let creds = XOAuth1Credentials(consumerKey: "k", consumerSecret: "s", accessToken: "t", accessTokenSecret: "ts")

        var verifiedHandle: String?
        var diaryLogged: (String, String)?
        await state.performSend(
            payload: [first, second, third],
            spec: spec,
            account: account,
            credentials: creds,
            onVerifiedHandle: { _, handle in verifiedHandle = handle },
            onPostedToDiary: { text, url in diaryLogged = (text, url) }
        )

        XCTAssertEqual(state.lastPostedURLs, [postedFirst.url])
        XCTAssertEqual(verifiedHandle, "testuser")
        XCTAssertEqual(diaryLogged?.0, first.text)
        XCTAssertEqual(diaryLogged?.1, postedFirst.url)
        XCTAssertEqual(state.statusNotice?.isError, true)
        XCTAssertEqual(state.posts.map(\.id), [second.id, third.id])
    }

    func testCredentialCacheAvoidsKeychainLookupAndReflectsUpdates() {
        let backend = PartialFailXBackend()
        let (state, dir) = makeIsolatedState(backend: backend)
        defer { try? FileManager.default.removeItem(at: dir) }
        let account = XAccountProfile(id: "acct-cache-test", name: "Cache", handle: nil)

        XCTAssertFalse(state.hasCachedCredentials(for: account))
        state.setCredentialPresent(true, for: account.id)
        XCTAssertTrue(state.hasCachedCredentials(for: account))
        state.setCredentialPresent(false, for: account.id)
        XCTAssertFalse(state.hasCachedCredentials(for: account))
    }

    func testCleanupManagedMediaOnlyRemovesUnreferencedFilesInsideMediaDir() throws {
        let backend = PartialFailXBackend()
        let (state, dir) = makeIsolatedState(backend: backend)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        try fm.createDirectory(at: state.mediaDir, withIntermediateDirectories: true)

        let managedUnref = state.mediaDir.appendingPathComponent("test-unref-\(UUID().uuidString).png")
        let managedRef = state.mediaDir.appendingPathComponent("test-ref-\(UUID().uuidString).png")
        let externalFile = fm.temporaryDirectory.appendingPathComponent("notchpad-ext-\(UUID().uuidString).png")
        defer {
            try? fm.removeItem(at: managedUnref)
            try? fm.removeItem(at: managedRef)
            try? fm.removeItem(at: externalFile)
        }
        try Data([1]).write(to: managedUnref)
        try Data([2]).write(to: managedRef)
        try Data([3]).write(to: externalFile)

        state.posts = [XThreadPostDraft(text: "Keep ref", attachmentPaths: [managedRef.path])]
        state.cleanupManagedMedia([managedUnref.path, managedRef.path, externalFile.path])

        XCTAssertFalse(fm.fileExists(atPath: managedUnref.path))
        XCTAssertTrue(fm.fileExists(atPath: managedRef.path))
        XCTAssertTrue(fm.fileExists(atPath: externalFile.path))
    }
}
