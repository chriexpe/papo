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
