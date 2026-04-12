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

/// A focused mutator for receiver/this/method-call shape rewrites.
///
/// It performs local rewrites only:
///  - function call -> method call
///  - method call <-> computed method call
///  - receiver rebinding to a different visible value
public class ReceiverMutator: BaseInstructionMutator {
    private let maxProgramSizeForAdditionalInputs = 800
    private var currentProgramSize = 0

    public init() {
        super.init(maxSimultaneousMutations: 2)
    }

    public override func beginMutation(of program: Program) {
        currentProgramSize = program.size
    }

    public override func canMutate(_ instr: Instruction) -> Bool {
        switch instr.op.opcode {
        case .callFunction(_), .callMethod(_), .callComputedMethod(_):
            return true
        default:
            return false
        }
    }

    public override func mutate(_ instr: Instruction, _ b: ProgramBuilder) {
        var inouts = b.adopt(instr.inouts)
        let outputsAndInnerOutputs = Array(inouts[instr.numInputs...])
        let fixedArityMutationAllowed = b.hasVisibleJsVariables
            && currentProgramSize < maxProgramSizeForAdditionalInputs

        let newOp: Operation
        switch instr.op.opcode {
        case .callFunction(let op):
            guard b.hasVisibleJsVariables else {
                b.adopt(instr)
                return
            }

            // Rewrite plain call into a method call on a (possibly) different receiver.
            let args = Array(inouts[1..<instr.numInputs])
            let receiver = b.randomJsVariable()
            let methodName = b.type(of: receiver).randomMethod() ?? b.randomMethodName()
            inouts = [receiver] + args + outputsAndInnerOutputs
            newOp = CallMethod(methodName: methodName, numArguments: op.numArguments, isGuarded: op.isGuarded)

        case .callMethod(let op):
            let methodMutationAction = chooseUniform(
                from: fixedArityMutationAllowed ? ["toComputed", "rebindReceiver"] : ["rebindReceiver"])
            let args = Array(inouts[1..<instr.numInputs])
            var receiver = inouts[0]
            if b.hasVisibleJsVariables {
                receiver = b.randomJsVariable()
            }

            if methodMutationAction == "toComputed" {
                let key = b.randomJsVariable()
                inouts = [receiver, key] + args + outputsAndInnerOutputs
                newOp = CallComputedMethod(numArguments: op.numArguments, isGuarded: op.isGuarded)
            } else {
                inouts = [receiver] + args + outputsAndInnerOutputs
                let methodName = b.type(of: receiver).randomMethod() ?? op.methodName
                newOp = CallMethod(methodName: methodName, numArguments: op.numArguments, isGuarded: op.isGuarded)
            }

        case .callComputedMethod(let op):
            let callFormAction = chooseUniform(from: ["toNamedMethod", "rebindReceiver"])
            let receiver = b.hasVisibleJsVariables ? b.randomJsVariable() : inouts[0]
            let args = Array(inouts[2..<instr.numInputs])
            if callFormAction == "toNamedMethod" {
                let methodName = b.type(of: receiver).randomMethod() ?? b.randomMethodName()
                inouts = [receiver] + args + outputsAndInnerOutputs
                newOp = CallMethod(methodName: methodName, numArguments: op.numArguments, isGuarded: op.isGuarded)
            } else {
                let key = inouts[1]
                inouts = [receiver, key] + args + outputsAndInnerOutputs
                newOp = CallComputedMethod(numArguments: op.numArguments, isGuarded: op.isGuarded)
            }

        default:
            b.adopt(instr)
            return
        }

        assert(instr.flags == .empty)
        b.append(Instruction(newOp, inouts: inouts, flags: .empty))
    }
}
