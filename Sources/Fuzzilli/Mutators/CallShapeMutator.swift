// Copyright 2026 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
// https://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

/// A focused mutator for call-shape mutations.
///
/// It performs local instruction rewrites to keep minimization overhead low:
///  - increase/decrease actual argument count by one
///  - toggle spread usage
///  - switch between spread and non-spread call forms
public class CallShapeMutator: BaseInstructionMutator {
    private let maxProgramSizeForArityGrowth = 800
    private var currentProgramSize = 0

    public init() {
        super.init(maxSimultaneousMutations: 2)
    }

    public override func beginMutation(of program: Program) {
        currentProgramSize = program.size
    }

    public override func canMutate(_ instr: Instruction) -> Bool {
        switch instr.op.opcode {
        case .callFunction(_),
            .callFunctionWithSpread(_),
            .construct(_),
            .constructWithSpread(_),
            .callMethod(_),
            .callMethodWithSpread(_),
            .callComputedMethod(_),
            .callComputedMethodWithSpread(_):
            return true
        default:
            return false
        }
    }

    public override func mutate(_ instr: Instruction, _ b: ProgramBuilder) {
        let fixedInputs: Int
        switch instr.op.opcode {
        case .callFunction(_), .callFunctionWithSpread(_), .construct(_), .constructWithSpread(_):
            fixedInputs = 1
        case .callMethod(_), .callMethodWithSpread(_):
            fixedInputs = 1
        case .callComputedMethod(_), .callComputedMethodWithSpread(_):
            fixedInputs = 2
        default:
            b.adopt(instr)
            return
        }

        var inouts = b.adopt(instr.inouts)
        let outputsAndInnerOutputs = Array(inouts[instr.numInputs...])
        var inputs = Array(inouts[..<instr.numInputs])
        var arguments = Array(inputs[fixedInputs...])

        let canGrow = b.hasVisibleJsVariables && currentProgramSize < maxProgramSizeForArityGrowth

        let newOp: Operation
        switch instr.op.opcode {
        case .callFunction(let op):
            var actions = growthActions(canGrow: canGrow, canShrink: op.numArguments > 0)
            if op.numArguments > 0 || canGrow {
                actions.append("toSpread")
            }
            let action = chooseUniform(from: actions)
            if action == "grow" {
                arguments.append(b.randomJsVariable())
            } else if action == "shrink" {
                arguments.removeLast()
            } else if action == "toSpread" && arguments.isEmpty {
                arguments.append(b.randomJsVariable())
            }
            let callee = inputs[0]
            inputs = [callee] + arguments
            if action == "toSpread" {
                newOp = CallFunctionWithSpread(
                    numArguments: arguments.count,
                    spreads: spreads(for: arguments.count),
                    isGuarded: op.isGuarded)
            } else {
                newOp = CallFunction(numArguments: arguments.count, isGuarded: op.isGuarded)
            }

        case .callFunctionWithSpread(let op):
            var spreads = op.spreads
            let action = chooseUniform(from: growthActions(canGrow: canGrow, canShrink: op.numArguments > 0) + ["toggleSpread", "toDirect"])
            if action == "grow" {
                arguments.append(b.randomJsVariable())
                spreads.append(Bool.random())
            } else if action == "shrink" {
                arguments.removeLast()
                spreads.removeLast()
            } else if action == "toggleSpread", !spreads.isEmpty {
                let index = Int.random(in: 0..<spreads.count)
                spreads[index] = !spreads[index]
            }
            let callee = inputs[0]
            inputs = [callee] + arguments
            if action == "toDirect" {
                newOp = CallFunction(numArguments: arguments.count, isGuarded: op.isGuarded)
            } else {
                newOp = CallFunctionWithSpread(
                    numArguments: arguments.count, spreads: normalized(spreads), isGuarded: op.isGuarded)
            }

        case .construct(let op):
            var actions = growthActions(canGrow: canGrow, canShrink: op.numArguments > 0)
            if op.numArguments > 0 || canGrow {
                actions.append("toSpread")
            }
            let action = chooseUniform(from: actions)
            if action == "grow" {
                arguments.append(b.randomJsVariable())
            } else if action == "shrink" {
                arguments.removeLast()
            } else if action == "toSpread" && arguments.isEmpty {
                arguments.append(b.randomJsVariable())
            }
            let constructor = inputs[0]
            inputs = [constructor] + arguments
            if action == "toSpread" {
                newOp = ConstructWithSpread(
                    numArguments: arguments.count, spreads: spreads(for: arguments.count), isGuarded: op.isGuarded)
            } else {
                newOp = Construct(numArguments: arguments.count, isGuarded: op.isGuarded)
            }

        case .constructWithSpread(let op):
            var spreads = op.spreads
            let action = chooseUniform(from: growthActions(canGrow: canGrow, canShrink: op.numArguments > 0) + ["toggleSpread", "toDirect"])
            if action == "grow" {
                arguments.append(b.randomJsVariable())
                spreads.append(Bool.random())
            } else if action == "shrink" {
                arguments.removeLast()
                spreads.removeLast()
            } else if action == "toggleSpread", !spreads.isEmpty {
                let index = Int.random(in: 0..<spreads.count)
                spreads[index] = !spreads[index]
            }
            let constructor = inputs[0]
            inputs = [constructor] + arguments
            if action == "toDirect" {
                newOp = Construct(numArguments: arguments.count, isGuarded: op.isGuarded)
            } else {
                newOp = ConstructWithSpread(
                    numArguments: arguments.count, spreads: normalized(spreads), isGuarded: op.isGuarded)
            }

        case .callMethod(let op):
            var actions = growthActions(canGrow: canGrow, canShrink: op.numArguments > 0)
            if op.numArguments > 0 || canGrow {
                actions.append("toSpread")
            }
            let action = chooseUniform(from: actions)
            if action == "grow" {
                arguments.append(b.randomJsVariable())
            } else if action == "shrink" {
                arguments.removeLast()
            } else if action == "toSpread" && arguments.isEmpty {
                arguments.append(b.randomJsVariable())
            }
            let receiver = inputs[0]
            inputs = [receiver] + arguments
            if action == "toSpread" {
                newOp = CallMethodWithSpread(
                    methodName: op.methodName, numArguments: arguments.count, spreads: spreads(for: arguments.count),
                    isGuarded: op.isGuarded)
            } else {
                newOp = CallMethod(methodName: op.methodName, numArguments: arguments.count, isGuarded: op.isGuarded)
            }

        case .callMethodWithSpread(let op):
            var spreads = op.spreads
            let action = chooseUniform(from: growthActions(canGrow: canGrow, canShrink: op.numArguments > 0) + ["toggleSpread", "toDirect"])
            if action == "grow" {
                arguments.append(b.randomJsVariable())
                spreads.append(Bool.random())
            } else if action == "shrink" {
                arguments.removeLast()
                spreads.removeLast()
            } else if action == "toggleSpread", !spreads.isEmpty {
                let index = Int.random(in: 0..<spreads.count)
                spreads[index] = !spreads[index]
            }
            let receiver = inputs[0]
            inputs = [receiver] + arguments
            if action == "toDirect" {
                newOp = CallMethod(methodName: op.methodName, numArguments: arguments.count, isGuarded: op.isGuarded)
            } else {
                newOp = CallMethodWithSpread(
                    methodName: op.methodName, numArguments: arguments.count, spreads: normalized(spreads),
                    isGuarded: op.isGuarded)
            }

        case .callComputedMethod(let op):
            var actions = growthActions(canGrow: canGrow, canShrink: op.numArguments > 0)
            if op.numArguments > 0 || canGrow {
                actions.append("toSpread")
            }
            let action = chooseUniform(from: actions)
            if action == "grow" {
                arguments.append(b.randomJsVariable())
            } else if action == "shrink" {
                arguments.removeLast()
            } else if action == "toSpread" && arguments.isEmpty {
                arguments.append(b.randomJsVariable())
            }
            let receiver = inputs[0]
            let key = inputs[1]
            inputs = [receiver, key] + arguments
            if action == "toSpread" {
                newOp = CallComputedMethodWithSpread(
                    numArguments: arguments.count, spreads: spreads(for: arguments.count), isGuarded: op.isGuarded)
            } else {
                newOp = CallComputedMethod(numArguments: arguments.count, isGuarded: op.isGuarded)
            }

        case .callComputedMethodWithSpread(let op):
            var spreads = op.spreads
            let action = chooseUniform(from: growthActions(canGrow: canGrow, canShrink: op.numArguments > 0) + ["toggleSpread", "toDirect"])
            if action == "grow" {
                arguments.append(b.randomJsVariable())
                spreads.append(Bool.random())
            } else if action == "shrink" {
                arguments.removeLast()
                spreads.removeLast()
            } else if action == "toggleSpread", !spreads.isEmpty {
                let index = Int.random(in: 0..<spreads.count)
                spreads[index] = !spreads[index]
            }
            let receiver = inputs[0]
            let key = inputs[1]
            inputs = [receiver, key] + arguments
            if action == "toDirect" {
                newOp = CallComputedMethod(numArguments: arguments.count, isGuarded: op.isGuarded)
            } else {
                newOp = CallComputedMethodWithSpread(
                    numArguments: arguments.count, spreads: normalized(spreads), isGuarded: op.isGuarded)
            }

        default:
            b.adopt(instr)
            return
        }

        inouts = inputs + outputsAndInnerOutputs

        assert(instr.flags == .empty)
        b.append(Instruction(newOp, inouts: inouts, flags: .empty))
    }

    private func growthActions(canGrow: Bool, canShrink: Bool) -> [String] {
        var actions = [String]()
        if canGrow { actions.append("grow") }
        if canShrink { actions.append("shrink") }
        return actions.isEmpty ? ["noop"] : actions
    }

    private func spreads(for numArguments: Int) -> [Bool] {
        guard numArguments > 0 else {
            fatalError(
                "Internal error: spreads() called with numArguments <= 0, which violates the invariant that spread operations require at least one argument.")
        }
        return normalized((0..<numArguments).map { _ in Bool.random() })
    }

    private func normalized(_ spreads: [Bool]) -> [Bool] {
        guard !spreads.isEmpty else { return spreads }
        if spreads.contains(true) { return spreads }
        var spreads = spreads
        spreads[Int.random(in: 0..<spreads.count)] = true
        return spreads
    }
}
