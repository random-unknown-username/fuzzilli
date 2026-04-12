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

public class MaglevPreparationMutator: Mutator {
    override func mutate(_ program: Program, using b: ProgramBuilder, for fuzzer: Fuzzer) -> Program? {
        var candidates = [Int]()
        for instr in program.code {
            switch instr.op.opcode {
            case .callFunction(_), .callFunctionWithSpread(_), .construct(_), .constructWithSpread(_):
                if b.type(of: instr.input(0)).Is(.function()) {
                    candidates.append(instr.index)
                }
            default:
                break
            }
        }

        guard let target = candidates.randomElement() else {
            return nil
        }

        b.adopting {
            for instr in program.code {
                if instr.index == target {
                    let callee = b.adopt(instr.input(0))
                    b.prepareFunctionForOptimization(callee)
                    b.optimizeMaglevOnNextCall(callee)
                }
                b.adopt(instr)
            }
        }

        return b.finalize()
    }
}
