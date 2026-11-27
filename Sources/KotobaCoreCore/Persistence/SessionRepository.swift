import Foundation

public protocol SessionRepository {
    func saveSession(_ session: StudySession) throws
    func fetchSessions() throws -> [StudySession]
    func saveAnswer(_ answer: AnswerHistory) throws
    func fetchAnswers(sessionID: UUID?) throws -> [AnswerHistory]
}
