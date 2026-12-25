// Sends one byte to the PC: a start bit, 8 data bits, then a stop bit
module uart_tx #(
    parameter CLOCKS_PER_BIT = 219    // 25.2 MHz / 115200 baud
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       send,
    input  wire [7:0] data,
    output wire       busy,
    output wire       tx
);

    reg [7:0] clock_count;
    reg [3:0] bits_left;
    reg [8:0] shift;

    assign busy = (bits_left != 0);
    assign tx   = shift[0];           // the line rests high

    always @(posedge clk) begin
        if (reset) begin
            clock_count <= 0;
            bits_left   <= 0;
            shift       <= 9'h1FF;
        end else if (!busy) begin
            if (send) begin
                shift       <= {data, 1'b0};
                bits_left   <= 10;
                clock_count <= 0;
            end
        end else if (clock_count == CLOCKS_PER_BIT - 1) begin
            clock_count <= 0;
            bits_left   <= bits_left - 1'b1;
            shift       <= {1'b1, shift[8:1]};
        end else begin
            clock_count <= clock_count + 1'b1;
        end
    end

endmodule
