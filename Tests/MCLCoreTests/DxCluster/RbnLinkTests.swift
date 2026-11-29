import Testing
@testable import MCLCore

/// Port of `dxcluster/RbnLinkTest` (4), moved to the page RBN uses now (MCL-29): the old `dxsd1/dxsd1.php?c=…&t=dx`
/// redirects to `main.php` and drops the call; `main.php` reads `spotted_call` and `rows` from the address.
@Suite struct RbnLinkTests {

    @Test func buildsSpotSearchForOwnStation() {
        #expect(RbnLink.spotsOfStation("OK1K") == "https://www.reversebeacon.net/main.php?rows=25&spotted_call=OK1K")
    }

    @Test func callsignIsUppercasedAndTrimmed() {
        #expect(RbnLink.spotsOfStation("  ok1xoe ")
                == "https://www.reversebeacon.net/main.php?rows=25&spotted_call=OK1XOE")
    }

    @Test func slashInPortableCallIsEncoded() {
        // An unencoded slash would break the address into a path.
        #expect(RbnLink.spotsOfStation("OK1K/P")
                == "https://www.reversebeacon.net/main.php?rows=25&spotted_call=OK1K%2FP")
    }

    @Test func withoutCallsignThereIsNothingToOpen() {
        #expect(RbnLink.spotsOfStation("") == nil)
        #expect(RbnLink.spotsOfStation(nil) == nil)
    }

    /// The Info window offers 25 / 50 / 100 (N1MM); a count the page does not have becomes the nearest lower one.
    @Test func theNumberOfSpotsIsOneThePageOffers() {
        #expect(RbnLink.rowOptions == [25, 50, 100])
        for rows in RbnLink.rowOptions {
            #expect(RbnLink.spotsOfStation("OK1K", rows: rows)?.contains("rows=\(rows)&") == true)
        }
        #expect(RbnLink.spotsOfStation("OK1K", rows: 60)?.contains("rows=50&") == true)
        #expect(RbnLink.spotsOfStation("OK1K", rows: 1)?.contains("rows=5&") == true)
        #expect(RbnLink.spotsOfStation("OK1K", rows: 1_000)?.contains("rows=100&") == true)
    }
}
