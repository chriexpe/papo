//! What the choices about messages come to.

import PapoModel
import Testing

struct MessageLookTests {
    @Test func theClosestSpacingHasNoPicturesOfPeople() {
        var look = MessageLook()
        #expect(look.hasAvatars)
        look.spacing = .extraCompact
        #expect(!look.hasAvatars)
        look.spacing = .compact
        look.showsAvatars = false
        #expect(!look.hasAvatars)
    }

    @Test func messagesComeCloserWithEachSpacing() {
        let spacings: [MessageLook.Spacing] = [.comfortable, .normal, .compact, .extraCompact]
        let gaps = spacings.map { spacing in
            var look = MessageLook()
            look.spacing = spacing
            return look.gapAboveGroup
        }
        #expect(gaps == gaps.sorted(by: >))
        #expect(Set(gaps).count == gaps.count)
    }
}
