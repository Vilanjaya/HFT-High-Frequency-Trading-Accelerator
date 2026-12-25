// Turns 8 bits of colour into the 10 bit TMDS code used by HDMI and DVI.
// Step 1 reduces the number of bit changes, step 2 keeps the number of ones
// and zeros on the cable balanced.
module tmds_encoder (
    input  wire       clk,
    input  wire       reset,
    input  wire [7:0] data,
    input  wire [1:0] control,    // sent instead of colour during blanking
    input  wire       visible,
    output reg  [9:0] code
);

    // Step 1: chain the bits together with XOR or XNOR
    wire [3:0] ones_in = data[0] + data[1] + data[2] + data[3] +
                         data[4] + data[5] + data[6] + data[7];
    wire use_xnor = (ones_in > 4) || (ones_in == 4 && data[0] == 0);

    wire [8:0] q;
    assign q[0] = data[0];
    assign q[8] = ~use_xnor;

    genvar i;
    generate
        for (i = 1; i < 8; i = i + 1) begin : chain
            assign q[i] = q[i-1] ^ data[i] ^ use_xnor;
        end
    endgenerate

    // Step 2: "extra" is how many more ones than zeros are in q[7:0]
    wire [3:0] ones_q = q[0] + q[1] + q[2] + q[3] + q[4] + q[5] + q[6] + q[7];
    wire signed [5:0] extra = $signed({1'b0, ones_q, 1'b0}) - 6'sd8;

    reg signed [5:0] balance;     // running total of ones minus zeros sent

    always @(posedge clk) begin
        if (reset || !visible) begin
            balance <= 0;
            case (control)
                2'b00: code <= 10'b1101010100;
                2'b01: code <= 10'b0010101011;
                2'b10: code <= 10'b0101010100;
                2'b11: code <= 10'b1010101011;
            endcase
        end else if (balance == 0 || extra == 0) begin
            code    <= {~q[8], q[8], q[8] ? q[7:0] : ~q[7:0]};
            balance <= q[8] ? balance + extra : balance - extra;
        end else if ((balance > 0) == (extra > 0)) begin
            // This byte would make the imbalance worse, so send it inverted
            code    <= {1'b1, q[8], ~q[7:0]};
            balance <= balance - extra + (q[8] ? 6'sd2 : 6'sd0);
        end else begin
            code    <= {1'b0, q[8], q[7:0]};
            balance <= balance + extra - (q[8] ? 6'sd0 : 6'sd2);
        end
    end

endmodule
