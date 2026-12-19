import Combine
import Foundation

/// Drives S3 "Interests" (onboarding 2 of 3): pick 3 or 4 interests, pick an icebreaker prompt,
/// write an answer of up to 100 characters. All of it is public: shown on match cards and requests.
final class InterestsViewModel: ObservableObject {
    /// In the order the user picked them.
    @Published private(set) var selected: [String] = []
    @Published var promptID: String?
    @Published var answer: String = "" {
        didSet {
            // Cut paste-ins down to the limit (typing past it is blocked the same way).
            if answer.count > IcebreakerPrompt.answerLimit {
                answer = String(answer.prefix(IcebreakerPrompt.answerLimit))
            }
        }
    }
    @Published private(set) var canContinue = false
    @Published private(set) var isLoading = true
    @Published private(set) var isSaving = false
    @Published private(set) var isFinished = false
    @Published var errorMessage: String?
    /// Goes up each time a 5th interest is tapped, to play the warning haptic.
    @Published private(set) var limitHitCount = 0

    let interests = InterestCatalog.all
    let prompts = IcebreakerPrompt.all

    private let profileService: ProfileServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(profileService: ProfileServiceProtocol) {
        self.profileService = profileService

        Publishers.CombineLatest3($selected, $promptID, $answer)
            .map { selected, promptID, answer in
                Self.isValid(selected: selected, promptID: promptID, answer: answer)
            }
            .removeDuplicates()
            .assign(to: &$canContinue)

        load()
    }

    var counterText: String {
        "\(selected.count) of \(InterestCatalog.maximum)"
    }

    var answerCounterText: String {
        "\(answer.count)/\(IcebreakerPrompt.answerLimit)"
    }

    var selectedPrompt: IcebreakerPrompt? {
        promptID.flatMap(IcebreakerPrompt.with(id:))
    }

    func isSelected(_ interest: String) -> Bool {
        selected.contains(interest)
    }

    /// Selects or unselects. A 5th selection does nothing except bump `limitHitCount`.
    func toggle(_ interest: String) {
        if let index = selected.firstIndex(of: interest) {
            selected.remove(at: index)
        } else if selected.count < InterestCatalog.maximum {
            selected.append(interest)
        } else {
            limitHitCount += 1
        }
    }

    static func isValid(selected: [String], promptID: String?, answer: String) -> Bool {
        let countOK = (InterestCatalog.minimum...InterestCatalog.maximum).contains(selected.count)
        let promptOK = promptID.flatMap(IcebreakerPrompt.with(id:)) != nil
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return countOK && promptOK && !trimmed.isEmpty && trimmed.count <= IcebreakerPrompt.answerLimit
    }

    /// Opens the form with what was saved before. Saved interests no longer in the list are dropped.
    private func load() {
        profileService.loadInterests()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] _ in
                    self?.isLoading = false
                },
                receiveValue: { [weak self] saved in
                    guard let self, let saved else { return }
                    self.selected = Array(saved.interests.filter(self.interests.contains).prefix(InterestCatalog.maximum))
                    self.promptID = IcebreakerPrompt.with(id: saved.promptID)?.id
                    self.answer = saved.answer
                }
            )
            .store(in: &cancellables)
    }

    func save() {
        guard canContinue, !isSaving, let promptID else { return }
        errorMessage = nil
        isSaving = true

        let details = InterestsDetails(
            interests: selected,
            promptID: promptID,
            answer: answer.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        profileService.saveInterests(details)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isSaving = false
                    switch completion {
                    case .finished:
                        self.isFinished = true
                    case .failure(let error):
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }
}
