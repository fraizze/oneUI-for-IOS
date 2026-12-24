# The application's own tests in the Simulator: changed

changed: 359 tests of 356: 352 passed, 6 failed, 1 skipped.

No result for 1: HomePlainInfoTests/infoIsAPlainButtonAndNoMenuIsThere.

- DefaultGuestTests/theFixturesAreTheLoadersBoundsAndTheCoreLimitIsEightAtMost(): failed. Expectation failed: (1...8).map { policy.maximumMiB(vCPUs: $0) } == bounds (1...8).map { policy.maximumMiB(vCPUs: $0) } → [7168, 7168, 7168, 7168, 7168, 7168, 7168, 7168] bounds → [7616, 7616, 7552, 7552, 7488, 7488, 7488, 7488]: limit 8192 MiB
- StartHandoverTests/aLaunchThatAsksForTheJitWhereTheBuildHasNoneStatesTheGadgetsAndAsksNoDebugger(): failed. Expectation failed: await until { run.hasBegun }: the run never began / Expectation failed: rig.runtime.statedEngine == .gadgets rig.runtime.statedEngine → nil
- StartHandoverTests/aLaunchThatKeepsTheGadgetsStatesThemToTheRuntimeBeforeItRuns(): failed. Expectation failed: await until { run.hasBegun }: the run never began / Expectation failed: rig.runtime.statedEngine == .gadgets rig.runtime.statedEngine → nil
- StartHandoverTests/aLaunchThatLeavesTheEngineOpenStatesTheGadgetsWhenNothingIsPrepared(): failed. Expectation failed: await until { run.hasBegun }: the run never began / Expectation failed: rig.runtime.statedEngine == .gadgets rig.runtime.statedEngine → nil / Expectation failed: rig.runtime.statedEngine?.statement == 2 rig.runtime.statedEngine?.statement → nil
- StartHandoverTests/aStartThatReachesTheRuntimeBehindTheScreenBootsAtTheReturn(): failed. Expectation failed: await until { run.hasBegun }: the return never let the boot go
- StartHandoverTests/whereTheJitIsNotOfferedARequiredJitStatesTheGadgetsAndSaysWhy(): failed. Expectation failed: await until { run.hasBegun }: the run never began / Expectation failed: rig.runtime.statedEngine == .gadgets rig.runtime.statedEngine → nil
