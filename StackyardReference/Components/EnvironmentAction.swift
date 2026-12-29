/// An action passed through the environment. It equals every other action,
/// so views that read it do not redraw when the view that makes it does.
/// Its closure must only write state. Values it reads stay as they were on
/// the first pass.
struct EnvironmentAction<Input>: Equatable {
    private let run: (Input) -> Void

    init(_ run: @escaping (Input) -> Void) {
        self.run = run
    }

    func callAsFunction(_ input: Input) { run(input) }

    static func == (lhs: Self, rhs: Self) -> Bool { true }
}

extension EnvironmentAction where Input == Void {
    func callAsFunction() { run(()) }
}
