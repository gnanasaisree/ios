import Combine
import Foundation

/// Drives S2 "Your identity": private age, "I am" and "Show me" for matching.
/// The public name is the username chosen right after sign-in, so there's no name field here.
final class IdentityViewModel: ObservableObject {
    static let ageRange = 18...99

    @Published var age: Int?
    @Published var gender: Gender?
    @Published var showMe: ShowMe?
    @Published private(set) var canContinue = false
    @Published private(set) var isLoading = true
    @Published private(set) var isSaving = false
    @Published private(set) var isFinished = false
    @Published var errorMessage: String?

    private let profileService: ProfileServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(profileService: ProfileServiceProtocol) {
        self.profileService = profileService

        Publishers.CombineLatest3($age, $gender, $showMe)
            .map { age, gender, showMe in
                let ageOK = age.map(Self.ageRange.contains) ?? false
                return ageOK && gender != nil && showMe != nil
            }
            .removeDuplicates()
            .assign(to: &$canContinue)

        load()
    }

    /// Opens the form with what was saved before, if anything.
    private func load() {
        profileService.loadIdentity()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] _ in
                    self?.isLoading = false
                },
                receiveValue: { [weak self] saved in
                    guard let self, let saved else { return }
                    self.age = saved.age
                    self.gender = saved.gender
                    self.showMe = saved.showMe
                }
            )
            .store(in: &cancellables)
    }

    func save() {
        guard canContinue, !isSaving, let age, let gender, let showMe else { return }
        errorMessage = nil
        isSaving = true

        profileService.saveIdentity(IdentityDetails(age: age, gender: gender, showMe: showMe))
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
