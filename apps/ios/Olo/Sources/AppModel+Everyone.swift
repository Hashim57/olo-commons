import Foundation
import OloKit
import SwiftUI
import UIKit

/// The Olo brain choice kept with the account, organising conversations, feature tips at intervals,
/// the upgrade suggestion, and the haptic for people who cannot hear the answer arrive.
extension AppModel {
    // MARK: The Olo brain

    static let brainChosenKey = "olo.brainChosen"

    /// Applies the account's choice. When it was never made: a choice made on this iPhone before is saved
    /// to the account; otherwise the one-time question is shown.
    func syncBrainChoice() async {
        guard api.token != nil, let state = try? await api.brainSharingState() else { return }
        switch state {
        case .chosen(let share):
            brainFromServer = true
            brain = share
            brainFromServer = false
            UserDefaults.standard.set(true, forKey: AppModel.brainChosenKey)
        case .notAsked:
            if UserDefaults.standard.bool(forKey: AppModel.brainChosenKey) {
                _ = try? await api.setBrainSharing(brain)
            } else if !needsTerms {
                showBrainChoice = true
            }
        case .unknown:
            break
        }
    }

    /// The answer to the one-time question, or a change from the chip or Settings.
    func chooseBrain(_ share: Bool) {
        showBrainChoice = false
        if brain == share { saveBrainChoice(share) } else { brain = share }
    }

    func saveBrainChoice(_ share: Bool) {
        UserDefaults.standard.set(true, forKey: AppModel.brainChosenKey)
        guard api.token != nil else { return }
        Task { _ = try? await api.setBrainSharing(share) }
    }

    // MARK: Conversations: pin, group, delete

    /// The groups in use, A to Z.
    var groups: [String] {
        Array(Set(conversations.compactMap { $0.folder?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func setPinned(_ c: Conversation, _ pinned: Bool) {
        organise(c, folder: c.folder, pinned: pinned)
    }

    /// Puts a conversation in a group, or takes it out with nil.
    func move(_ c: Conversation, to group: String?) {
        let name = group?.trimmingCharacters(in: .whitespacesAndNewlines)
        organise(c, folder: (name?.isEmpty ?? true) ? nil : String(name!.prefix(60)), pinned: c.isPinned)
    }

    private func organise(_ c: Conversation, folder: String?, pinned: Bool) {
        // Shown at once; the server's list replaces it when it answers.
        if let i = conversations.firstIndex(where: { $0.id == c.id }) {
            conversations[i].folder = folder
            conversations[i].isPinned = pinned
        }
        Task {
            do {
                try await api.updateOrganization(.init(conversationId: c.id, folder: folder, folderColor: nil, isPinned: pinned))
            } catch {
                banner = "That change could not be saved. Check your connection and try again."
            }
            await loadConversations()
        }
    }

    /// Deletes a conversation everywhere (the web and the Mac too).
    func delete(_ c: Conversation) {
        conversations.removeAll { $0.id == c.id }
        if conversationId == c.id { newConversation() }
        Task {
            do { try await api.deleteConversation(id: c.id) } catch { banner = "The conversation could not be deleted. Try again." }
            await loadConversations()
        }
    }

    // MARK: Feature tips

    /// Set once a launch has been counted, however often the chat appears.
    private static var tipsStarted = false

    /// Counts this opening of Olo (once per launch) and puts up a tip if one is due.
    func startTips() {
        guard !AppModel.tipsStarted else { return }
        AppModel.tipsStarted = true
        var state = FeatureTips.visited(FeatureTips.load())
        if let next = FeatureTips.next(state, now: Date(), platform: .iphone) {
            state = FeatureTips.shown(next, state, now: Date())
            tip = next
        }
        FeatureTips.save(state)
    }

    /// The tip was tried or put away: it does not come back.
    func finishTip() {
        guard let tip else { return }
        FeatureTips.save(FeatureTips.finished(tip, FeatureTips.load()))
        self.tip = nil
    }

    var tipsOn: Bool {
        get { !FeatureTips.load().off }
        set { var s = FeatureTips.load(); s.off = !newValue; FeatureTips.save(s); if !newValue { tip = nil }; objectWillChange.send() }
    }

    // MARK: Plans

    /// Under a tenth of the month's messages left on Starter: suggest Growth, at most once a day.
    var upgradeSuggestion: String? {
        guard let e = entitlement, quotaBanner == nil,
              PlanChange.shouldSuggestUpgrade(tier: e.tier, subscribed: e.subscribed, remaining: e.messagesRemaining, limit: e.messageLimit) else { return nil }
        if let last = UserDefaults.standard.object(forKey: AppModel.upgradeDismissedKey) as? Date, Date().timeIntervalSince(last) < 24 * 3600 { return nil }
        let growth = OloProduct.phoneGrowthMonthly.messagesPerMonth
        return "\(e.messagesRemaining) of your \(e.messageLimit) messages are left this month. Olo Growth has \(growth.formatted()) a month, and you can share it with up to four people."
    }

    static let upgradeDismissedKey = "olo.upgradeDismissed"

    func dismissUpgradeSuggestion() {
        UserDefaults.standard.set(Date(), forKey: AppModel.upgradeDismissedKey)
        objectWillChange.send()
    }

    // MARK: For people who cannot hear the answer arrive

    static let answerHapticKey = "olo.answerHaptic"

    /// A distinct tap when an answer is complete, for people who cannot hear it begin (Olo for everyone).
    func answerArrived() {
        guard UserDefaults.standard.bool(forKey: AppModel.answerHapticKey) else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
