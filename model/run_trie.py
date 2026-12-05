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

"""Implements a run-prefix trie for multi-template shared computation, sharing
a node by run value only, not length, since DTW already tolerates duration differences."""

from dataclasses import dataclass, field


@dataclass
class TrieNode:
    value: int = None
    children: dict = field(default_factory=dict)
    template_ids: set = field(default_factory=set)
    depth: int = 0


class RunPrefixTrie:
    def __init__(self, eps=0):
        self.eps = eps
        self.root = TrieNode(depth=0)
        self.n_templates = 0

    def _quantize(self, value):
        return round(value / (2 * self.eps + 1)) if self.eps > 0 else value

    def insert(self, template_id, run_values):
        """Inserts one template's run_values, the per-run quantized levels for its channel.
        For multi-channel, concatenate a channel tag into the value."""
        self.n_templates += 1
        node = self.root
        node.template_ids.add(template_id)
        for v in run_values:
            qv = self._quantize(v)
            if qv not in node.children:
                node.children[qv] = TrieNode(value=qv, depth=node.depth + 1)
            node = node.children[qv]
            node.template_ids.add(template_id)

    def node_count(self):
        """Counts trie nodes excluding root, the unique-work denominator."""
        count = 0
        stack = [self.root]
        while stack:
            n = stack.pop()
            for child in n.children.values():
                count += 1
                stack.append(child)
        return count

    def independent_work_units(self):
        """Computes per-run work if every template were matched independently, the
        sum of each template's run-sequence length."""
        total = 0
        stack = [self.root]
        while stack:
            n = stack.pop()
            for child in n.children.values():
                total += len(child.template_ids)
                stack.append(child)
        return total

    def compute_reduction(self):
        """Computes the fraction of per-run work saved by trie sharing vs independent
        per-template matching. Returns (independent_units, trie_nodes, reduction_fraction)."""
        independent = self.independent_work_units()
        shared = self.node_count()
        reduction = 1.0 - (shared / independent) if independent > 0 else 0.0
        return independent, shared, reduction


def self_test():
    trie = RunPrefixTrie(eps=0)
    trie.insert("keyword_A", [10, 10, 30])
    trie.insert("keyword_B", [10, 10, 50, 50])
    trie.insert("keyword_C", [99, 1, 2])

    independent, shared, reduction = trie.compute_reduction()
    assert independent == 10, f"expected 10 independent work units, got {independent}"

    assert shared == 8, f"expected 8 trie nodes, got {shared}"
    assert abs(reduction - (1 - 8 / 10)) < 1e-9

    print(f"run_trie.self_test: independent={independent}, shared={shared}, "
          f"reduction={reduction:.2%} -- all checks passed")


if __name__ == "__main__":
    self_test()
