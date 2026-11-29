import Foundation
import MCLCore

/// The CAT window's „Test spojení" (MCL-147): the steps of `CatConnectionTest` for the active rig, off the main
/// thread; the result stays shown until the next test.
extension RigModel {

    /// Runs the test of the active rig (rig 2 in SO2R when it is active); a test running already is not doubled.
    public func runConnectionTest() {
        guard !connectionTestRunning else { return }
        let index: Int = vfo.activeCatIndex
        let rc: RigConfig = index == 1 ? config.config.rig2 : config.config.rig
        let connected: Bool = snapshot(vfo: vfo.activeVfo).connected
        let environment: CatConnectionTest.Environment = catTest
        connectionTestRunning = true
        connectionTestSteps = nil
        Task { [weak self] in
            let steps: [CatConnectionTest.Step] = await withCheckedContinuation { continuation in
                let thread = Thread {
                    continuation.resume(returning: CatConnectionTest.run(rc, catConnected: connected,
                                                                         environment: environment))
                }
                thread.name = "mcl.cat-connection-test"
                thread.start()
            }
            guard let self else { return }
            self.connectionTestSteps = steps
            self.connectionTestRunning = false
        }
    }
}
