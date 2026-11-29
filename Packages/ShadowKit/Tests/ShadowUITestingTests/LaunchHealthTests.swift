import Testing

@testable import ShadowUITesting

@Suite("LaunchHealth", TestTimeLimit.quick)
struct LaunchHealthTests {
  @Test("should relaunch once when the tab bar has no identifiers")
  func shouldRelaunchOnBareTabBar() {
    var relaunches = 0
    let retried = LaunchHealth.settle(hasBareTabBar: { true }, relaunch: { relaunches += 1 })
    #expect(retried)
    #expect(relaunches == 1)
  }

  @Test("should not relaunch when the tab bar is identified")
  func shouldKeepHealthyLaunch() {
    var relaunches = 0
    let retried = LaunchHealth.settle(hasBareTabBar: { false }, relaunch: { relaunches += 1 })
    #expect(!retried)
    #expect(relaunches == 0)
  }

  @Test("should check the tab bar only once, so a second bad launch is not retried")
  func shouldCheckOnce() {
    var checks = 0
    _ = LaunchHealth.settle(
      hasBareTabBar: {
        checks += 1
        return true
      }, relaunch: {})
    #expect(checks == 1)
  }
}
