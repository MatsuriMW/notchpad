import XCTest
@testable import NotchPadCore

final class GitHubModelsTests: XCTestCase {
    func testRepoRefValidation() {
        let valid = GitHubRepoRef(fullName: "MatsuriMW/roam-backlinks")
        XCTAssertNotNil(valid)
        XCTAssertEqual(valid?.htmlURL, "https://github.com/MatsuriMW/roam-backlinks")
        XCTAssertNil(GitHubRepoRef(fullName: "invalid"))
        XCTAssertNil(GitHubRepoRef(fullName: "owner/repo/extra"))
        XCTAssertNil(GitHubRepoRef(fullName: "bad\"owner/repo"))
    }

    func testBuildQueryContainsViewerAndAliases() {
        let repos = [
            GitHubRepoRef(fullName: "MatsuriMW/goblin-translator")!,
            GitHubRepoRef(fullName: "Jianing1117/notchpad")!,
        ]
        let q = GitHubGraphQL.buildQuery(repos: repos)
        XCTAssertTrue(q.contains("viewer { login }"))
        XCTAssertTrue(q.contains("r0: repository(owner: \"MatsuriMW\", name: \"goblin-translator\")"))
        XCTAssertTrue(q.contains("r1: repository(owner: \"Jianing1117\", name: \"notchpad\")"))
        XCTAssertTrue(q.contains("statusCheckRollup { state }"))
        XCTAssertTrue(q.contains("reviewDecision"))
        XCTAssertTrue(q.contains("mergeable"))
        XCTAssertTrue(q.contains("reviewRequests(first: 5)"))
    }

    func testDecodeResponseHandlesPartialErrorsBotsAndExternalPriority() {
        let repos = [
            GitHubRepoRef(fullName: "MatsuriMW/goblin-translator")!,
            GitHubRepoRef(fullName: "MatsuriMW/missing")!,
        ]
        let json = """
        {
          "errors": [{ "message": "Could not resolve to a Repository with the name 'MatsuriMW/missing'." }],
          "data": {
            "viewer": { "login": "MatsuriMW" },
            "r0": {
              "nameWithOwner": "MatsuriMW/goblin-translator",
              "pullRequests": {
                "nodes": [
                  {
                    "number": 1,
                    "title": "Own newer PR",
                    "url": "https://github.com/MatsuriMW/goblin-translator/pull/1",
                    "isDraft": false,
                    "createdAt": "2026-12-23T10:00:00Z",
                    "updatedAt": "2026-12-23T12:00:00Z",
                    "author": { "login": "MatsuriMW", "__typename": "User" },
                    "comments": { "totalCount": 1 },
                    "labels": { "nodes": [] },
                    "commits": { "nodes": [{ "commit": { "statusCheckRollup": { "state": "SUCCESS" } } }] }
                  },
                  {
                    "number": 2,
                    "title": "Dependabot bump",
                    "url": "https://github.com/MatsuriMW/goblin-translator/pull/2",
                    "isDraft": false,
                    "createdAt": "2026-12-22T10:00:00Z",
                    "updatedAt": "2026-12-23T11:00:00Z",
                    "author": { "login": "dependabot", "__typename": "Bot" },
                    "comments": { "totalCount": 0 },
                    "labels": { "nodes": [{ "name": "dependencies" }] },
                    "commits": { "nodes": [{ "commit": { "statusCheckRollup": { "state": "FAILURE" } } }] }
                  },
                  {
                    "number": 3,
                    "title": "External contributor fix",
                    "url": "https://github.com/MatsuriMW/goblin-translator/pull/3",
                    "isDraft": true,
                    "createdAt": "2026-12-20T10:00:00Z",
                    "updatedAt": "2026-12-21T08:00:00Z",
                    "author": { "login": "alice", "__typename": "User" },
                    "comments": { "totalCount": 2 },
                    "labels": { "nodes": [] },
                    "commits": { "nodes": [{ "commit": { "statusCheckRollup": { "state": "PENDING" } } }] }
                  }
                ]
              },
              "issues": {
                "nodes": [
                  {
                    "number": 4,
                    "title": "Bug report",
                    "url": "https://github.com/MatsuriMW/goblin-translator/issues/4",
                    "createdAt": "2026-12-22T00:00:00Z",
                    "updatedAt": "2026-12-23T09:00:00Z",
                    "author": { "login": "bob", "__typename": "User" },
                    "comments": { "totalCount": 3 },
                    "labels": { "nodes": [{ "name": "bug" }] }
                  }
                ]
              }
            },
            "r1": null
          }
        }
        """.data(using: .utf8)!

        let result = GitHubGraphQL.decodeResponse(json, repos: repos)
        guard case .success(let res) = result else { return XCTFail("Expected success with partial error") }
        XCTAssertEqual(res.viewerLogin, "MatsuriMW")
        XCTAssertEqual(res.partialWarnings.count, 1)
        XCTAssertEqual(res.items.count, 4)

        // External human PR (#3) must be sorted first despite older updatedAt
        XCTAssertEqual(res.items[0].number, 3)
        XCTAssertTrue(res.items[0].isExternal)
        XCTAssertFalse(res.items[0].isBot)
        XCTAssertTrue(res.items[0].isDraft)
        XCTAssertEqual(res.items[0].ciState, .pending)

        // Remaining sorted by updatedAt desc: #1 (12:00), #2 (11:00), #4 (09:00)
        XCTAssertEqual(res.items[1].number, 1)
        XCTAssertFalse(res.items[1].isExternal)
        XCTAssertEqual(res.items[1].ciState, .success)

        XCTAssertEqual(res.items[2].number, 2)
        XCTAssertTrue(res.items[2].isBot)
        XCTAssertEqual(res.items[2].ciState, .failure)

        XCTAssertEqual(res.items[3].number, 4)
        XCTAssertEqual(res.items[3].kind, .issue)
    }

    func testFilterByReposIsCaseInsensitiveAndCacheRoundTrips() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let a = GitHubItem(id: "a#1", repo: "MatsuriMW/roam-backlinks", kind: .pr, number: 1, title: "A", url: "https://example.com/a", author: "u", isExternal: false, isBot: false, isDraft: false, ciState: .success, commentCount: 0, createdAt: now, updatedAt: now)
        let b = GitHubItem(id: "b#2", repo: "MatsuriMW/removed-repo", kind: .issue, number: 2, title: "B", url: "https://example.com/b", author: "u", isExternal: true, isBot: false, isDraft: false, ciState: .neutral, commentCount: 0, createdAt: now, updatedAt: now)

        let filtered = GitHubGraphQL.filterByRepos([a, b], repos: ["matsurimw/roam-backlinks"])
        XCTAssertEqual(filtered, [a])
        XCTAssertTrue(GitHubGraphQL.filterByRepos([a, b], repos: []).isEmpty)

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchpad-gh-cache-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let cache = DiskSnapshotCache<GitHubFetchResult>(fileURL: tmp)
        let payload = GitHubFetchResult(items: filtered, viewerLogin: "MatsuriMW", partialWarnings: [])
        cache.save(payload, at: now)
        XCTAssertEqual(cache.load()?.value, payload)
    }

    func testAttentionReasonsReviewMergeableAndBotExclusion() {
        let repos = [GitHubRepoRef(fullName: "MatsuriMW/app")!]
        let json = """
        {
          "data": {
            "viewer": { "login": "MatsuriMW" },
            "r0": {
              "nameWithOwner": "MatsuriMW/app",
              "pullRequests": {
                "nodes": [
                  {
                    "number": 10,
                    "title": "Own conflict + changes requested",
                    "url": "https://github.com/MatsuriMW/app/pull/10",
                    "isDraft": false,
                    "reviewDecision": "CHANGES_REQUESTED",
                    "mergeable": "CONFLICTING",
                    "createdAt": "2026-12-23T09:00:00Z",
                    "updatedAt": "2026-12-23T10:00:00Z",
                    "author": { "login": "MatsuriMW", "__typename": "User" },
                    "comments": { "totalCount": 1 },
                    "labels": { "nodes": [{ "name": "urgent" }] },
                    "reviewRequests": { "nodes": [{ "requestedReviewer": { "login": "matsurimw" } }] },
                    "commits": { "nodes": [{ "commit": { "statusCheckRollup": { "state": "FAILURE" } } }] }
                  },
                  {
                    "number": 11,
                    "title": "Bot failing CI should not trigger attention",
                    "url": "https://github.com/MatsuriMW/app/pull/11",
                    "isDraft": false,
                    "reviewDecision": "REVIEW_REQUIRED",
                    "mergeable": "CONFLICTING",
                    "createdAt": "2026-12-23T11:00:00Z",
                    "updatedAt": "2026-12-23T12:00:00Z",
                    "author": { "login": "dependabot[bot]", "__typename": "Bot" },
                    "comments": { "totalCount": 0 },
                    "labels": { "nodes": [] },
                    "reviewRequests": { "nodes": [] },
                    "commits": { "nodes": [{ "commit": { "statusCheckRollup": { "state": "FAILURE" } } }] }
                  }
                ]
              },
              "issues": { "nodes": [] }
            }
          }
        }
        """.data(using: .utf8)!

        guard case .success(let res) = GitHubGraphQL.decodeResponse(json, repos: repos) else {
            return XCTFail("Expected success")
        }
        XCTAssertEqual(res.items.count, 2)
        // #10 needs attention and must sort before bot #11 despite older updatedAt
        let pr10 = res.items[0]
        XCTAssertEqual(pr10.number, 10)
        XCTAssertEqual(pr10.reviewDecision, .changesRequested)
        XCTAssertEqual(pr10.mergeable, .conflicting)
        XCTAssertTrue(pr10.reviewRequestedForViewer)
        XCTAssertTrue(pr10.needsAttention)
        XCTAssertEqual(pr10.attentionReasons, [.ciFailed, .conflict, .changesRequested, .reviewRequired])

        let bot11 = res.items[1]
        XCTAssertTrue(bot11.isBot)
        XCTAssertFalse(bot11.needsAttention)
        XCTAssertTrue(bot11.attentionReasons.isEmpty)
    }

    func testGroupByRepoOrderingAndDisplayName() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let ownQuiet = GitHubItem(id: "q1", repo: "MatsuriMW/alpha", kind: .issue, number: 1, title: "Q", url: "u", author: "MatsuriMW", isExternal: false, isBot: false, isDraft: false, ciState: .neutral, commentCount: 0, createdAt: now, updatedAt: now)
        let upstream = GitHubItem(id: "u1", repo: "Jianing1117/notchpad", kind: .pr, number: 2, title: "U", url: "u", author: "alice", isExternal: true, isBot: false, isDraft: false, ciState: .success, commentCount: 0, createdAt: now, updatedAt: now.addingTimeInterval(-3600))
        let ownAtt = GitHubItem(id: "a1", repo: "MatsuriMW/beta", kind: .pr, number: 3, title: "A", url: "u", author: "MatsuriMW", isExternal: false, isBot: false, isDraft: false, ciState: .failure, commentCount: 0, createdAt: now, updatedAt: now.addingTimeInterval(-600))

        let groups = GitHubGraphQL.groupByRepo([ownQuiet, upstream, ownAtt], configuredRepos: ["MatsuriMW/alpha", "MatsuriMW/beta", "Jianing1117/notchpad"])
        XCTAssertEqual(groups.count, 3)
        // Attention groups come first sorted by latestUpdate desc: beta (-600) -> notchpad (-3600) -> alpha (quiet)
        XCTAssertEqual(groups.map(\.repo), ["MatsuriMW/beta", "Jianing1117/notchpad", "MatsuriMW/alpha"])
        XCTAssertEqual(groups[0].displayName(viewerLogin: "MatsuriMW"), "beta")
        XCTAssertEqual(groups[1].displayName(viewerLogin: "MatsuriMW"), "Jianing1117/notchpad")
        XCTAssertEqual(groups[0].repoURL, "https://github.com/MatsuriMW/beta")
        XCTAssertEqual(groups[1].repoURL, "https://github.com/Jianing1117/notchpad")
        XCTAssertEqual(groups[0].attentionCount, 1)
        XCTAssertEqual(groups[2].attentionCount, 0)
    }

    func testDecodeLegacySnapshotJSONDefaultsNewFields() throws {
        let legacy = """
        {
          "id": "MatsuriMW/goblin-translator#pr-1",
          "repo": "MatsuriMW/goblin-translator",
          "kind": "pr",
          "number": 1,
          "title": "Legacy cached PR",
          "url": "https://github.com/MatsuriMW/goblin-translator/pull/1",
          "author": "MatsuriMW",
          "isExternal": false,
          "isBot": false,
          "isDraft": false,
          "ciState": "success",
          "commentCount": 1,
          "createdAt": 1798000000,
          "updatedAt": 1798000000
        }
        """.data(using: .utf8)!

        let item = try JSONDecoder().decode(GitHubItem.self, from: legacy)
        XCTAssertEqual(item.labels, [])
        XCTAssertEqual(item.reviewDecision, .none)
        XCTAssertEqual(item.mergeable, .unknown)
        XCTAssertFalse(item.reviewRequestedForViewer)
    }
}
