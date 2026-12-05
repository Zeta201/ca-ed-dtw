// Synthesis experiment isolating the 40-input AND-reduction behind dtw_array.v's
// all_settled signal, to check its standalone timing and area.
module and_reduction_40(input wire [39:0] stable_bits, output wire all_settled);
    assign all_settled = &stable_bits;
endmodule
