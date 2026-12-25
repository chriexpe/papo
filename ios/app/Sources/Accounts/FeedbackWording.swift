//! The words for everything that can stand between a person and a server.

import PapoModel
import SwiftUI

extension FeedbackLine {
    /// iOS may be keeping the app from a server that did not answer; it does not say so.
    static let localNetwork = FeedbackLine(
        text: "Couldn’t connect. Check that Local Network is on for Papo in Settings.",
        action: .openSettings)

    init(_ line: AddingServer.Line) {
        switch line {
        case .address(let problem): self.init(problem)
        case .unencrypted: self.init(text: "Unencrypted connection.", tone: .warning)
        case .alreadyAdded(let server):
            self.init(
                text: "You already added \(server.shortAddress).", tone: .warning,
                action: .open(serverId: server.id))
        case .localNetwork: self = .localNetwork
        case .failed(let problem): self.init(problem)
        }
    }

    init(_ problem: TypedAddress.Problem) {
        let text: LocalizedStringResource =
            switch problem {
            case .scheme: "Use http:// or https://."
            case .userinfo: "Remove the username and password from the address."
            case .query: "No “?” in the address."
            case .fragment: "No “#” in the address."
            case .malformed: "Invalid address."
            }
        self.init(text: text)
    }

    init(_ problem: AddServerProblem) {
        switch problem {
        case .invalidAddress: self.init(TypedAddress.Problem.malformed)
        case .unreachable: self.init(text: "Couldn’t connect.", action: .tryAgain)
        case .notPapo: self.init(text: "This isn’t a Papo server.")
        case .notSetUp: self.init(text: "This server hasn’t been set up yet.")
        case .failed: self.init(text: "Something went wrong.")
        }
    }

    init(_ problem: SignIn.Problem) {
        switch problem {
        case .wrongServerPassword: self.init(text: "Wrong password.")
        case .wrongCredentials: self.init(text: "Wrong username or password.")
        case .banned: self.init(text: "This account is banned from the server.")
        case .usernameTaken: self.init(text: "That name is taken.")
        case .tooManyAttempts:
            self.init(text: "Too many attempts. Wait a moment.", tone: .warning)
        case .noAnswer: self.init(text: "The server didn’t respond.", action: .tryAgain)
        case .keychain: self.init(text: "Couldn’t save the password on this device.")
        case .failed: self.init(text: "Something went wrong.")
        }
    }

    init(_ problem: ServerSetup.Problem) {
        switch problem {
        case .owner(let problem): self.init(problem)
        case .server(let problem): self.init(problem)
        case .failed: self.init(text: "Something went wrong.")
        }
    }

    init(_ problem: PasswordChange.Problem) {
        switch problem {
        case .different: self.init(text: "The passwords don’t match.")
        case .refused: self = .refusedPassword
        case .tooManyAttempts: self.init(SignIn.Problem.tooManyAttempts)
        case .noAnswer: self.init(SignIn.Problem.noAnswer)
        case .unclear: self = .unclearPassword
        case .failed: self.init(SignIn.Problem.failed)
        }
    }

    init(_ problem: Recovery.Problem) {
        switch problem {
        case .invalidLink: self = .invalidLink
        case .noPlace: self.init(text: "Choose the server that this link is for.")
        case .otherServer: self.init(text: "This link is for another server.")
        case .address(let line): self.init(line)
        case .passwordRefused: self = .refusedPassword
        case .tooManyAttempts: self.init(SignIn.Problem.tooManyAttempts)
        case .noAnswer: self.init(SignIn.Problem.noAnswer)
        case .unclear: self = .unclearPassword
        case .failed: self.init(SignIn.Problem.failed)
        }
    }

    init(_ problem: RecoveryOffer.Problem) {
        switch problem {
        case .tooManyAttempts: self.init(SignIn.Problem.tooManyAttempts)
        case .noAnswer: self.init(SignIn.Problem.noAnswer)
        case .failed: self.init(SignIn.Problem.failed)
        }
    }

    static let invalidLink = FeedbackLine(text: "Invalid or expired link.")

    /// Only a server that asks for more than `PasswordRule` says so.
    private static let refusedPassword = FeedbackLine(
        text: "The server wants a stronger password.")

    private static let unclearPassword = FeedbackLine(
        text: "The server didn’t respond. The password may have changed.", tone: .warning)

    init(_ notice: SignIn.Notice) {
        let text: LocalizedStringResource =
            switch notice {
            case .sessionExpired: "Session expired. Sign in again."
            case .accessExpired: "Access expired. Enter the password again."
            }
        self.init(text: text, tone: .warning)
    }
}
