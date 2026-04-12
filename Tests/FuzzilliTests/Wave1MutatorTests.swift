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

import XCTest

@testable import Fuzzilli

class Wave1MutatorTests: XCTestCase {
    func testCallShapeMutatorCanRewriteCallShape() {
        let fuzzer = makeMockFuzzer(config: Configuration(logLevel: .error))
        let b = fuzzer.makeBuilder()
        let callee = b.createNamedVariable(forBuiltin: "Object")
        let arg = b.loadInt(13)
        b.callFunction(callee, withArgs: [arg])
        let program = b.finalize()
        let callInstr = program.code.last!

        let mutator = CallShapeMutator()
        mutator.beginMutation(of: program)

        var sawShapeChange = false
        for _ in 0..<50 {
            let mb = fuzzer.makeBuilder()
            mb.adopting {
                mutator.mutate(callInstr, mb)
            }
            let mutated = mb.finalize()
            XCTAssertTrue(mutated.code.isStaticallyValid())
            let mutatedInstr = mutated.code[0]
            switch mutatedInstr.op.opcode {
            case .callFunctionWithSpread(_):
                sawShapeChange = true
            case .callFunction(_):
                sawShapeChange = sawShapeChange || (mutatedInstr.numInputs != callInstr.numInputs)
            default:
                break
            }
            if sawShapeChange {
                break
            }
        }
        XCTAssertTrue(sawShapeChange)
    }

    func testCallShapeMutatorDisablesArityGrowthOnLargePrograms() {
        let fuzzer = makeMockFuzzer(config: Configuration(logLevel: .error))
        let b = fuzzer.makeBuilder()
        for i in 0..<820 {
            b.loadInt(Int64(i))
        }
        let callee = b.createNamedVariable(forBuiltin: "Object")
        b.callFunction(callee, withArgs: [])
        let program = b.finalize()
        let callInstr = program.code.last!

        let mutator = CallShapeMutator()
        mutator.beginMutation(of: program)

        for _ in 0..<20 {
            let mb = fuzzer.makeBuilder()
            mb.adopting {
                mutator.mutate(callInstr, mb)
            }
            let mutated = mb.finalize()
            XCTAssertTrue(mutated.code.isStaticallyValid())
            let mutatedInstr = mutated.code[0]
            switch mutatedInstr.op.opcode {
            case .callFunction(let op):
                XCTAssertLessThanOrEqual(op.numArguments, 0)
            case .callFunctionWithSpread(let op):
                XCTAssertLessThanOrEqual(op.numArguments, 0)
            default:
                XCTFail("Unexpected opcode \(mutatedInstr.op.name)")
            }
        }
    }

    func testReceiverMutatorRewritesPlainCallIntoMethodCall() {
        let fuzzer = makeMockFuzzer(config: Configuration(logLevel: .error))
        let b = fuzzer.makeBuilder()
        let callee = b.createNamedVariable(forBuiltin: "Object")
        let arg = b.loadInt(7)
        b.callFunction(callee, withArgs: [arg])
        let program = b.finalize()
        let callInstr = program.code.last!

        let mutator = ReceiverMutator()
        mutator.beginMutation(of: program)

        let mb = fuzzer.makeBuilder()
        mb.adopting {
            mutator.mutate(callInstr, mb)
        }
        let mutated = mb.finalize()
        XCTAssertTrue(mutated.code.isStaticallyValid())
        XCTAssertEqual(mutated.code.count, 1)
        switch mutated.code[0].op.opcode {
        case .callMethod(_):
            break
        default:
            XCTFail("Expected CallMethod after receiver mutation")
        }
    }
}
