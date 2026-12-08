import Foundation

@inline(never)
func recurrence(_ state: inout UInt64, _ index: UInt64) {
    state = (state &* 6_364_136_223_846_793_005 &+ index &+ 1_442_695_040_888_963_407)
}

actor Counter {
    private var state: UInt64 = 0

    func step(_ index: UInt64) {
        recurrence(&state, index)
    }

    func result() -> UInt64 { state }

    func runBatch(_ iterations: UInt64) -> UInt64 {
        var batchState: UInt64 = 0
        for index in 0..<iterations {
            recurrence(&batchState, index)
        }
        return batchState
    }
}

@main
struct SwiftSafetyReference {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count == 3,
              let iterations = UInt64(args[2]),
              iterations > 0,
              ["local", "actor-batch", "actor-step"].contains(args[1]) else {
            fputs("usage: SwiftSafetyReference local|actor-batch|actor-step ITERATIONS\n", stderr)
            exit(2)
        }

        let start = DispatchTime.now().uptimeNanoseconds
        let result: UInt64

        if args[1] == "local" {
            var state: UInt64 = 0
            for index in 0..<iterations {
                recurrence(&state, index)
            }
            result = state
        } else if args[1] == "actor-batch" {
            let counter = Counter()
            result = await counter.runBatch(iterations)
        } else {
            let counter = Counter()
            for index in 0..<iterations {
                await counter.step(index)
            }
            result = await counter.result()
        }

        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        print("RESULT=\(result)")
        fputs("COMPUTE_NS=\(elapsed)\n", stderr)
    }
}
