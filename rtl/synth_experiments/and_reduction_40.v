// Copyright 2026 Dinitha Wijewardhana
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Isolates the 40-input AND-reduction behind dtw_array.v's all_settled signal
// to check its standalone timing and area.

module and_reduction_40(input wire [39:0] stable_bits, output wire all_settled);
    assign all_settled = &stable_bits;
endmodule
