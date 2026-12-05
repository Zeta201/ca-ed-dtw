"""Exact run-length-aware DTW, computed by sweeping over run-pairs instead of
frame-pairs. Produces the same cost as dense_dtw and is validated against it
via randomized testing."""

import numpy as np

from run_dtw import dense_dtw


def run_length_dtw(x_runs, y_runs, dist=lambda a, b: abs(a - b)):
    """Exact DTW cost between run-length encoded sequences (x_runs, y_runs),
    equivalent to dense_dtw on the expanded sequences. Global alignment."""
    # Each block boundary still costs O(block size), not the O(1)-per-cell
    # closed form the published AWarp/Froese algorithm achieves.
    if len(x_runs) == 0 or len(y_runs) == 0:
        return 0.0

    total_w = sum(length for _, length in y_runs)

    # row_above[j] = D at the top of the current row-block. Global alignment means
    # D[0,0]=0 and D[0,j>0]=inf, since no x frames have been consumed yet.
    row_above = np.full(total_w + 1, np.inf)
    row_above[0] = 0.0

    i_offset = 0
    for (xval, xlen) in x_runs:
        # current_left[a] = D[i_offset + a, 0], zero only at the very first row-block.
        current_left = np.full(xlen + 1, np.inf)
        if i_offset == 0:
            current_left[0] = 0.0

        next_row_above = np.empty(total_w + 1)
        j_offset = 0
        for (yval, ylen) in y_runs:
            d = dist(xval, yval)
            top = row_above[j_offset:j_offset + ylen + 1]

            # right_col[0] (a=0) reuses the known boundary top[ylen] directly, since the
            # min-formula below would double-count an edge and give a wrong, too-low cost.
            right_col = np.empty(xlen + 1)
            right_col[0] = top[ylen]
            for a in range(1, xlen + 1):
                k = np.arange(a + 1)
                via_left = np.min(current_left[:a + 1] + d * np.maximum(a - k, ylen))
                k2 = np.arange(ylen + 1)
                via_top = np.min(top + d * np.maximum(a, ylen - k2))
                right_col[a] = min(via_left, via_top)

            # bottom_row[0] (b=0) mirrors right_col[0], reusing the known boundary value.
            bottom_row = np.empty(ylen + 1)
            bottom_row[0] = current_left[xlen]
            for b in range(1, ylen + 1):
                k = np.arange(xlen + 1)
                via_left = np.min(current_left + d * np.maximum(xlen - k, b))
                k2 = np.arange(b + 1)
                via_top = np.min(top[:b + 1] + d * np.maximum(xlen, b - k2))
                bottom_row[b] = min(via_left, via_top)

            next_row_above[j_offset:j_offset + ylen + 1] = bottom_row
            current_left = right_col
            j_offset += ylen

        row_above = next_row_above
        i_offset += xlen

    return row_above[total_w]


def self_test():
    rng = np.random.default_rng(1)
    n_checks = 200
    mismatches = 0
    for trial in range(n_checks):
        n_runs_x = rng.integers(1, 4)
        n_runs_y = rng.integers(1, 4)
        x_runs = [(int(rng.integers(0, 5)), int(rng.integers(1, 4))) for _ in range(n_runs_x)]
        y_runs = [(int(rng.integers(0, 5)), int(rng.integers(1, 4))) for _ in range(n_runs_y)]

        x_dense = np.repeat([v for v, _ in x_runs], [l for _, l in x_runs])
        y_dense = np.repeat([v for v, _ in y_runs], [l for _, l in y_runs])

        expected = dense_dtw(x_dense, y_dense)
        got = run_length_dtw(x_runs, y_runs)
        if abs(expected - got) > 1e-6:
            mismatches += 1
            if mismatches <= 5:
                print(f"MISMATCH trial {trial}: x_runs={x_runs} y_runs={y_runs} "
                      f"expected={expected} got={got}")

    if mismatches == 0:
        print(f"run_length_dtw.self_test: all {n_checks} random checks passed")
    else:
        print(f"run_length_dtw.self_test: {mismatches}/{n_checks} MISMATCHES -- algorithm not yet correct")
    return mismatches == 0


if __name__ == "__main__":
    self_test()
