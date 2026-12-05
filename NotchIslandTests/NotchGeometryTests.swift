import CoreGraphics
import Testing
@testable import NotchIsland

@Suite("NotchGeometry")
struct NotchGeometryTests {
    // MacBook Pro 14" w domyślnej skali: 1512×982, notch 185×32.
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func computesNotchFromAuxiliaryAreas() {
        let geometry = NotchGeometry(
            screenFrame: screen,
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            auxiliaryTopRightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
        )
        #expect(geometry.hasNotch)
        #expect(geometry.notchRect == CGRect(x: 663.5, y: 950, width: 185, height: 32))
    }

    @Test func usesScreenOriginForSecondaryScreens() {
        // Ekran z notchem ustawiony na lewo od głównego, z przesuniętym początkiem.
        let frame = CGRect(x: -1512, y: 200, width: 1512, height: 982)
        let geometry = NotchGeometry(
            screenFrame: frame,
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            auxiliaryTopRightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
        )
        #expect(geometry.notchRect == CGRect(x: -848.5, y: 1150, width: 185, height: 32))
    }

    @Test func fallsBackToVirtualPillWithoutNotch() {
        let external = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let geometry = NotchGeometry(
            screenFrame: external,
            safeAreaTop: 0,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil
        )
        #expect(!geometry.hasNotch)
        #expect(geometry.notchRect == CGRect(x: 1512 + 1280 - NotchGeometry.virtualPillSize.width / 2, y: 1440 - 32,
                                         width: NotchGeometry.virtualPillSize.width, height: 32))
    }

    @Test func fallsBackWhenAreasLeaveNoGap() {
        let geometry = NotchGeometry(
            screenFrame: screen,
            safeAreaTop: 24,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 958, width: 756, height: 24),
            auxiliaryTopRightArea: CGRect(x: 756, y: 958, width: 756, height: 24)
        )
        #expect(!geometry.hasNotch)
    }

    @Test func panelFrameIsCenteredOnNotchAndPinnedToTop() {
        let geometry = NotchGeometry(
            screenFrame: screen,
            safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 663.5, height: 32),
            auxiliaryTopRightArea: CGRect(x: 848.5, y: 950, width: 663.5, height: 32)
        )
        let frame = geometry.topCenteredRect(size: CGSize(width: 600, height: 200))
        #expect(frame.midX == geometry.notchRect.midX)
        #expect(frame.maxY == screen.maxY)
        #expect(frame.height == 200)
    }
}
