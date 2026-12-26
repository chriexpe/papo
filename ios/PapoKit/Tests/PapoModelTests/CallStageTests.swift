//! Who gets a place on the page of a call, how large, and what a tap changes.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CallStageTests {
    private static let room = CGSize(width: 366, height: 560)

    private let stage = CallStage(talkers: FfiTalkers())

    @Test func twoCamerasAreSideBySideAndEverybodyElseToo() {
        let people = [person(1, camera: true), person(2), person(3, you: true, camera: true)]
        stage.arrange(facts(people, featured: people[0].ownTile))
        #expect(stage.spotlit == nil)
        #expect(Set(stage.places.map(\.id)) == Set(people.map(\.ownTile)))
        #expect(stage.faces.isEmpty)
        #expect(stage.places.allSatisfy { $0.frame.height >= 120 })
    }

    @Test func theOnlyCameraIsLargeAndTheOthersAreFaces() {
        let people = [person(1, camera: true), person(2), person(3, you: true)]
        stage.arrange(facts(people, featured: people[0].ownTile))
        #expect(stage.spotlit == people[0].ownTile)
        #expect(stage.places.map(\.id) == [people[0].ownTile])
        #expect(stage.faces == [people[1], people[2]])
    }

    @Test func aScreenIsLargeWithTwoCamerasUnderIt() throws {
        let people =
            [person(1, camera: true, screen: true)] + (2...4).map { person($0, camera: true) }
            + [person(5, you: true)]
        let screen = FfiTileKey(userId: people[0].userId, kind: .screen)
        stage.arrange(facts(people, featured: screen))
        #expect(stage.spotlit == screen)
        #expect(stage.places.count == 3)
        let large = try #require(stage.places.first)
        #expect(large.id == screen)
        #expect(stage.places.dropFirst().allSatisfy { $0.frame.minY >= large.frame.maxY })
        // Whoever has no place is among the faces, the account's own person last.
        #expect(stage.faces.count == 3 && stage.faces.last?.isYou == true)
    }

    @Test func inAWideRoomTheOthersAreBesideTheLargeOneAndTheirFacesUnderIt() throws {
        let people =
            [person(1, screen: true)] + (2...4).map { person($0, camera: true) }
            + [person(5, you: true)]
        let screen = FfiTileKey(userId: people[0].userId, kind: .screen)
        var facts = facts(people, featured: screen)
        facts.room = CGSize(width: 760, height: 380)
        stage.arrange(facts)
        #expect(stage.spotlit == screen && stage.places.count == 3)
        let large = try #require(stage.places.first)
        #expect(stage.places.dropFirst().allSatisfy { $0.frame.minX >= large.frame.maxX })
        let whole = CGRect(x: 0, y: 0, width: 760, height: 380 - CallStage.facesHeight)
        #expect(stage.places.allSatisfy { whole.contains($0.frame) })
    }

    @Test func theRowOfFacesStaysFreeWhereSomethingElseIsBesideThem() {
        let people = [person(1, camera: true), person(2, camera: true)]
        var facts = facts(people, featured: people[0].ownTile)
        facts.keepsFacesRow = true
        stage.arrange(facts)
        #expect(stage.faces.isEmpty)
        let end = facts.room.height - CallStage.facesHeight
        #expect(stage.places.allSatisfy { $0.frame.maxY <= end })
    }

    @Test func theOwnCameraAloneIsShownAndIsNeverTheLargeOne() {
        let people = [person(1), person(2, you: true, camera: true)]
        stage.arrange(facts(people, featured: nil))
        #expect(stage.spotlit == nil)
        #expect(stage.places.contains { $0.id == people[1].ownTile })
        stage.press(people[1].ownTile)
        #expect(stage.spotlit == nil)
    }

    @Test func aTapMakesOneLargeAndThenAllAlikeAgain() {
        let people = [person(1, camera: true), person(2, camera: true), person(3, you: true)]
        let first = facts(people, featured: people[0].ownTile)
        stage.arrange(first)
        stage.press(people[1].ownTile)
        #expect(stage.spotlit == people[1].ownTile)
        // News that changes nothing about who talks leaves it.
        stage.arrange(first)
        #expect(stage.spotlit == people[1].ownTile)
        stage.press(people[1].ownTile)
        #expect(stage.spotlit == nil)
    }

    @Test func theLargeOneGoesOnToWhoeverTalksNext() {
        let people = (1...3).map { person($0, camera: true) }
        stage.arrange(facts(people, featured: people[0].ownTile))
        stage.press(people[1].ownTile)
        stage.arrange(facts(people, featured: people[2].ownTile))
        #expect(stage.spotlit == people[2].ownTile)
        #expect(stage.places.count == 3)
    }

    @Test func inASmallRoomOneIsLargeUntilThePersonWantsAllAlike() {
        let people = (1...6).map { person($0, camera: true) } + [person(7, you: true)]
        var facts = facts(people, featured: people[0].ownTile)
        facts.room = CGSize(width: 366, height: 300)
        stage.arrange(facts)
        #expect(stage.spotlit == people[0].ownTile)
        stage.press(people[0].ownTile)
        #expect(stage.spotlit == nil)
        #expect(stage.places.allSatisfy { $0.frame.height >= 96 })
        #expect(stage.places.count + stage.faces.count == people.count)
    }

    @Test func whatThePersonChoseEndsWithTheCall() {
        let people = [person(1, camera: true), person(2, camera: true)]
        var facts = facts(people, featured: people[0].ownTile)
        let account = FfiAccountId(serverId: "server", userId: "me")
        facts.attempt = Attempt(account: account, number: 1)
        stage.arrange(facts)
        stage.press(people[1].ownTile)
        stage.arrange(facts)
        #expect(stage.spotlit == people[1].ownTile)
        facts.attempt = Attempt(account: account, number: 2)
        stage.arrange(facts)
        #expect(stage.spotlit == nil)
    }

    @Test func noMoreGetAPlaceThanTheServerSends() {
        let people = (1...9).map { person($0, camera: true) } + [person(10, you: true)]
        var facts = facts(people, featured: people[0].ownTile)
        facts.room = CGSize(width: 1000, height: 1000)
        stage.arrange(facts)
        #expect(stage.places.count == 6)
        #expect(stage.faces.count == 4)
    }

    @Test func aPinnedOneStaysLargeAndNothingShownIsNoStage() {
        let people = [person(1, camera: true), person(2, camera: true)]
        var facts = facts(people, featured: people[1].ownTile)
        facts.pinned = people[1].ownTile
        stage.arrange(facts)
        #expect(stage.spotlit == people[1].ownTile)
        stage.arrange(self.facts([person(1), person(2)], featured: nil))
        #expect(stage.places.isEmpty && stage.faces.isEmpty)
    }

    private func facts(_ people: [FfiCallPerson], featured: FfiTileKey?) -> CallStage.Facts {
        CallStage.Facts(people: people, featured: featured, room: Self.room)
    }

    private func person(
        _ number: Int, you: Bool = false, camera: Bool = false, screen: Bool = false
    ) -> FfiCallPerson {
        FfiCallPerson(
            userId: String(format: "00000000-0000-0000-0000-%012d", number), name: nil, isYou: you,
            isTalking: false, audio: .heard, showsCamera: camera, sharesScreen: screen)
    }
}
