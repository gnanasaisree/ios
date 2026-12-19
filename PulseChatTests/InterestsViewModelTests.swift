import Combine
import XCTest
@testable import PulseChat

final class InterestsViewModelTests: XCTestCase {
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    // MARK: - Catalog

    func testCatalogHasUniqueEntries() {
        XCTAssertEqual(Set(InterestCatalog.all).count, InterestCatalog.all.count)
        XCTAssertEqual(Set(IcebreakerPrompt.all.map(\.id)).count, IcebreakerPrompt.all.count)
        XCTAssertGreaterThanOrEqual(InterestCatalog.all.count, InterestCatalog.maximum)
    }

    // MARK: - Chips

    func testPickingIsCappedAtFour() {
        let viewModel = InterestsViewModel(profileService: ProfileServiceStub())
        let five = Array(InterestCatalog.all.prefix(5))

        five.forEach(viewModel.toggle)

        XCTAssertEqual(viewModel.selected, Array(five.prefix(4)))
        XCTAssertFalse(viewModel.isSelected(five[4]))
        XCTAssertEqual(viewModel.limitHitCount, 1)
        XCTAssertEqual(viewModel.counterText, "4 of 4")
    }

    func testTappingASelectedChipUnselectsIt() {
        let viewModel = InterestsViewModel(profileService: ProfileServiceStub())

        viewModel.toggle("Music")
        viewModel.toggle("Coffee")
        viewModel.toggle("Music")

        XCTAssertEqual(viewModel.selected, ["Coffee"])
        XCTAssertEqual(viewModel.counterText, "1 of 4")
    }

    // MARK: - Answer

    func testAnswerIsCutToOneHundredCharacters() {
        let viewModel = InterestsViewModel(profileService: ProfileServiceStub())

        viewModel.answer = String(repeating: "a", count: 130)

        XCTAssertEqual(viewModel.answer.count, IcebreakerPrompt.answerLimit)
        XCTAssertEqual(viewModel.answerCounterText, "100/100")
    }

    // MARK: - Continue

    func testContinueNeedsThreeInterestsAPromptAndAnAnswer() {
        XCTAssertFalse(InterestsViewModel.isValid(selected: ["Music", "Tech"], promptID: "perfect_sunday", answer: "Trek"))
        XCTAssertFalse(InterestsViewModel.isValid(selected: ["Music", "Tech", "Art"], promptID: nil, answer: "Trek"))
        XCTAssertFalse(InterestsViewModel.isValid(selected: ["Music", "Tech", "Art"], promptID: "no_such_prompt", answer: "Trek"))
        XCTAssertFalse(InterestsViewModel.isValid(selected: ["Music", "Tech", "Art"], promptID: "perfect_sunday", answer: "   \n"))
        XCTAssertTrue(InterestsViewModel.isValid(selected: ["Music", "Tech", "Art"], promptID: "perfect_sunday", answer: "Trek"))
        XCTAssertTrue(InterestsViewModel.isValid(selected: ["Music", "Tech", "Art", "Food"], promptID: "perfect_sunday", answer: "Trek"))
    }

    func testCanContinueFollowsTheForm() {
        let viewModel = InterestsViewModel(profileService: ProfileServiceStub())
        XCTAssertFalse(viewModel.canContinue)

        ["Music", "Tech", "Art"].forEach(viewModel.toggle)
        viewModel.promptID = "perfect_sunday"
        viewModel.answer = "Sunrise trek, then a 3-hour nap."
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.toggle("Art")
        awaitValue(viewModel.$canContinue, equals: false)
    }

    // MARK: - Load and save

    func testSavedInterestsFillTheForm() {
        let service = ProfileServiceStub()
        service.savedInterests = InterestsDetails(
            interests: ["Coffee", "Retired interest", "Books", "Travel"],
            promptID: "comfort_show",
            answer: "The Office, again."
        )

        let viewModel = InterestsViewModel(profileService: service)

        XCTAssertEqual(viewModel.selected, ["Coffee", "Books", "Travel"], "Interests no longer offered are dropped")
        XCTAssertEqual(viewModel.promptID, "comfort_show")
        XCTAssertEqual(viewModel.answer, "The Office, again.")
        XCTAssertFalse(viewModel.isLoading)
    }

    func testSaveSendsTrimmedDetailsAndFinishes() {
        let service = ProfileServiceStub()
        let viewModel = InterestsViewModel(profileService: service)
        ["Music", "Late night drives", "Coffee"].forEach(viewModel.toggle)
        viewModel.promptID = "late_night_food"
        viewModel.answer = "  Maggi at 2 am.  "
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertEqual(
            service.interestsSaveRequests.first,
            InterestsDetails(interests: ["Music", "Late night drives", "Coffee"], promptID: "late_night_food", answer: "Maggi at 2 am.")
        )
    }

    func testFailedSaveShowsMessage() {
        let service = ProfileServiceStub()
        service.saveInterestsResult = .failure(.offline)
        let viewModel = InterestsViewModel(profileService: service)
        ["Music", "Tech", "Art"].forEach(viewModel.toggle)
        viewModel.promptID = "perfect_sunday"
        viewModel.answer = "Trek"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$errorMessage, equals: ProfileError.offline.userMessage)
        XCTAssertFalse(viewModel.isFinished)
    }

    // MARK: - Helpers

    private func awaitValue<P: Publisher>(_ publisher: P, equals expected: P.Output, timeout: TimeInterval = 1.0)
    where P.Output: Equatable, P.Failure == Never {
        let exp = expectation(description: "Value \(String(describing: expected))")
        publisher
            .first(where: { $0 == expected })
            .sink { _ in exp.fulfill() }
            .store(in: &cancellables)
        wait(for: [exp], timeout: timeout)
    }
}
