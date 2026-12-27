import Foundation
import Testing

@testable import PapoModel

@Suite struct PanelRoomTests {
    /// How far the messages are lifted from where they are without a keyboard or a panel.
    private func lift(_ panel: PanelRoom.Panel, keyboard: CGFloat, forMessage: Bool) -> CGFloat {
        keyboard
            + PanelRoom(panel, keyboard: keyboard, usualKeyboard: 302, forMessage: forMessage)
            .reserved
    }

    @Test func theMessagesStayWhileKeyboardAndPanelChangePlaces() {
        let before = lift(.closed, keyboard: 302, forMessage: true)
        // The panel opens, the field loses the keyboard, and the keyboard goes.
        #expect(lift(.low, keyboard: 302, forMessage: true) == before)
        #expect(lift(.low, keyboard: 302, forMessage: false) == before)
        #expect(lift(.low, keyboard: 0, forMessage: false) == before)
        // The field gets it back, the keyboard comes, and the panel closes.
        #expect(lift(.low, keyboard: 0, forMessage: true) == before)
        #expect(lift(.low, keyboard: 302, forMessage: true) == before)
        #expect(lift(.closed, keyboard: 302, forMessage: true) == before)
    }

    @Test func theMessagesStayWhileTheSearchHasTheKeyboard() {
        let before = lift(.low, keyboard: 0, forMessage: false)
        #expect(lift(.tall, keyboard: 0, forMessage: false) == before)
        #expect(lift(.tall, keyboard: 302, forMessage: false) == before)
    }

    @Test func aLowPanelFillsWhatTheKeyboardLeaves() {
        func height(keyboard: CGFloat) -> CGFloat {
            PanelRoom(.low, keyboard: keyboard, usualKeyboard: 312, forMessage: false)
                .height(free: 600)
        }
        #expect(height(keyboard: 0) == 300)
        #expect(height(keyboard: 312) == 0)
        // As with a bar of suggestions that the usual keyboard has not.
        #expect(height(keyboard: 350) == 0)
    }

    @Test func aTallPanelLeavesSomeOfTheMessagesAndFitsAboveTheKeyboard() {
        func height(free: CGFloat, keyboard: CGFloat) -> CGFloat {
            PanelRoom(.tall, keyboard: keyboard, usualKeyboard: 312, forMessage: false)
                .height(free: free)
        }
        #expect(height(free: 600, keyboard: 0) == 516)
        #expect(height(free: 300, keyboard: 312) == 252)
        // Never less than the low one, as above a long draft.
        #expect(height(free: 320, keyboard: 0) == 300)
    }

    @Test func thePanelFollowsTheFingerDownToNothing() {
        func height(_ panel: PanelRoom.Panel, pulled: CGFloat) -> CGFloat {
            PanelRoom(panel, keyboard: 0, usualKeyboard: 312, forMessage: false)
                .height(free: 600, pulled: pulled)
        }
        #expect(height(.low, pulled: 100) == 400)
        #expect(height(.low, pulled: 400) == 516)
        #expect(height(.low, pulled: -100) == 200)
        #expect(height(.low, pulled: -400) == 0)
        #expect(height(.tall, pulled: -100) == 416)
        #expect(height(.closed, pulled: 100) == 0)
    }

    @Test func aPanelLetGoOffGoesOnOrToTheNearerHeight() {
        func panel(
            from panel: PanelRoom.Panel, pulled: CGFloat, speed: CGFloat = 0
        ) -> PanelRoom.Panel {
            PanelRoom(panel, keyboard: 0, usualKeyboard: 312, forMessage: false)
                .panel(free: 600, pulled: pulled, upwardPerSecond: speed)
        }
        // Between 300 and 516.
        #expect(panel(from: .low, pulled: 100) == .low)
        #expect(panel(from: .low, pulled: 120) == .tall)
        #expect(panel(from: .tall, pulled: -120) == .low)
        #expect(panel(from: .low, pulled: 20, speed: 300) == .tall)
        #expect(panel(from: .tall, pulled: -20, speed: -300) == .low)
        // Half of a low one is left, or less.
        #expect(panel(from: .low, pulled: -140) == .low)
        #expect(panel(from: .low, pulled: -160) == .closed)
        #expect(panel(from: .low, pulled: -10, speed: -300) == .closed)
        #expect(panel(from: .tall, pulled: -300, speed: -300) == .closed)
        #expect(panel(from: .closed, pulled: 200, speed: 300) == .closed)
    }

    @Test func overASearchesKeyboardAPanelOnlyShrinksWithASwipe() {
        let room = PanelRoom(.tall, keyboard: 312, usualKeyboard: 312, forMessage: false)
        #expect(room.height(free: 300, pulled: -200) == 252)
        #expect(room.panel(free: 300, pulled: -200, upwardPerSecond: 0) == .tall)
        #expect(room.panel(free: 300, pulled: -200, upwardPerSecond: -300) == .low)
    }

    @Test func aClosedPanelTakesNoRoom() {
        let room = PanelRoom(.closed, keyboard: 0, usualKeyboard: 312, forMessage: false)
        #expect(room.reserved == 0)
        #expect(room.height(free: 600) == 0)
        #expect(room.lowHeight == 300)
    }

    @Test func aBarAboveAHardwareKeyboardIsNoKeyboard() {
        #expect(!PanelRoom.isKeyboard(55))
        #expect(PanelRoom.isKeyboard(PanelRoom.assumedKeyboard))
    }
}
