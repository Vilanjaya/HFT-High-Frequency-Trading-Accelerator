// Receives bytes from the PC. "valid" is high for one clock per byte.
module uart_rx #(
    parameter CLOCKS_PER_BIT = 219    // 25.2 MHz / 115200 baud
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       rx,
    output reg        valid,
    output reg  [7:0] data
);

    // The PC has its own clock, so pass the signal through two registers first
    reg [1:0] rx_sync;
    always @(posedge clk)
        rx_sync <= {rx_sync[0], rx};
    wire line = rx_sync[1];

    reg [7:0] clock_count;
    reg [3:0] bit_number;             // 0 = start bit, 1 to 8 = data, 9 = stop bit
    reg       receiving;

    always @(posedge clk) begin
        valid <= 0;
        if (reset) begin
            receiving <= 0;
        end else if (!receiving) begin
            // A low line is a start bit. Wait half a bit to reach its middle.
            clock_count <= CLOCKS_PER_BIT / 2;
            bit_number  <= 0;
            receiving   <= !line;
        end else if (clock_count != 0) begin
            clock_count <= clock_count - 1'b1;
        end else begin
            clock_count <= CLOCKS_PER_BIT - 1;
            bit_number  <= bit_number + 1'b1;
            if (bit_number == 0) begin
                receiving <= !line;               // only noise if it is high again
            end else if (bit_number == 9) begin
                receiving <= 0;
                valid     <= line;                // the stop bit must be high
            end else begin
                data <= {line, data[7:1]};        // lowest bit comes first
            end
        end
    end

endmodule
