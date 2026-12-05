# Copyright 2026 Dinitha Wijewardhana
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Implements a confidence-adaptive controller that varies the run-merging
delta in real time based on how close the current partial match is to any template."""

import numpy as np


class ConfidenceAdaptiveController:
    def __init__(self, delta_min=0, delta_max=8, rejection_threshold=50.0):
        assert delta_min <= delta_max
        self.delta_min = delta_min
        self.delta_max = delta_max
        self.rejection_threshold = rejection_threshold

    def confidence(self, best_partial_cost):
        c = 1.0 - (best_partial_cost / self.rejection_threshold)
        return float(np.clip(c, 0.0, 1.0))

    def delta_for(self, best_partial_cost):
        c = self.confidence(best_partial_cost)
        return self.delta_min + (self.delta_max - self.delta_min) * (1.0 - c)


def self_test():
    ctrl = ConfidenceAdaptiveController(delta_min=0, delta_max=8, rejection_threshold=50.0)

    assert ctrl.confidence(60.0) == 0.0
    assert ctrl.delta_for(60.0) == 8

    assert ctrl.confidence(0.0) == 1.0
    assert ctrl.delta_for(0.0) == 0

    assert abs(ctrl.confidence(25.0) - 0.5) < 1e-9
    assert abs(ctrl.delta_for(25.0) - 4.0) < 1e-9

    costs = np.linspace(0, 60, 50)
    deltas = [ctrl.delta_for(c) for c in costs]
    assert all(deltas[i] <= deltas[i + 1] + 1e-9 for i in range(len(deltas) - 1)), (
        "delta must be monotonically non-decreasing as partial cost worsens"
    )

    print("confidence_controller.self_test: all checks passed")


if __name__ == "__main__":
    self_test()
