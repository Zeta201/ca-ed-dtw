"""Brute-force dense DTW reference implementation, used as ground truth for
validating the run-length-aware algorithm built in Phase 2."""

import numpy as np


def dense_dtw(x, y, dist=lambda a, b: abs(a - b)):
    """Global-alignment DTW cost between two 1D sequences. O(len(x) * len(y))."""
    n, m = len(x), len(y)
    D = np.full((n + 1, m + 1), np.inf)
    D[0, 0] = 0.0
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            cost = dist(x[i - 1], y[j - 1])
            D[i, j] = cost + min(D[i - 1, j], D[i, j - 1], D[i - 1, j - 1])
    return D[n, m]


def subsequence_dtw(x, y, dist=lambda a, b: abs(a - b)):
    """Subsequence DTW where template y must be fully consumed but input x
    gets a free start, so the match can begin at any point in x.

    Returns (best_cost, best_start_index_in_x).
    """
    n, m = len(x), len(y)
    D = np.full((n + 1, m + 1), np.inf)
    D[:, 0] = 0.0  # Free start, so matching can begin at any x position at zero cost.
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            cost = dist(x[i - 1], y[j - 1])
            D[i, j] = cost + min(D[i - 1, j], D[i, j - 1], D[i - 1, j - 1])
    best_end = int(np.argmin(D[:, m]))  # Free end, taking the cheapest x position where the full template matched.
    return D[best_end, m], best_end


def self_test():
    """Sanity checks before trusting this module for Phase 1 measurements."""
    rng = np.random.default_rng(0)

    # Identical sequences give zero cost.
    x = rng.integers(0, 10, size=20)
    assert dense_dtw(x, x) == 0.0, "identical sequences must have zero DTW cost"

    # Time-stretched sequences should still match well under DTW. This is the
    # property that makes run-merging viable.
    y = np.repeat(x, 3)
    cost_stretched = dense_dtw(x, y)
    assert cost_stretched < 1e-6, (
        f"a purely time-stretched copy should cost ~0 under DTW, got {cost_stretched}"
    )

    # Subsequence mode finds an embedded template regardless of prefix junk.
    template = np.array([5, 5, 7, 7, 7, 2])
    stream = np.concatenate([rng.integers(0, 10, size=15), template, rng.integers(0, 10, size=10)])
    cost, end = subsequence_dtw(stream, template)
    assert cost < 1e-6, f"exact embedded template should cost ~0, got {cost}"
    assert 15 <= end <= 15 + len(template) + 2, f"match end index {end} not near the true embedding"

    print("run_dtw.self_test: all checks passed")


if __name__ == "__main__":
    self_test()
