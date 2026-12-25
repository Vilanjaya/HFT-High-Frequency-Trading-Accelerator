// An 80x30 text screen. Each character is 8x16 pixels.
//
// Every cell holds 16 bits: {background colour, text colour, reverse, character}.
// The reverse bit swaps the two colours, which is useful for a cursor.
// The colour of a pixel comes out three clocks after its x and y go in.
module text_screen (
    input  wire        write_clk,     // may be unrelated to clk
    input  wire        clk,

    // New characters
    input  wire        write,
    input  wire [11:0] write_addr,    // row * 80 + column
    input  wire [15:0] write_data,

    // From the video timing
    input  wire [9:0]  x,
    input  wire [9:0]  y,
    output reg  [7:0]  red,
    output reg  [7:0]  green,
    output reg  [7:0]  blue
);

    // 2400 cells are used, split into two halves so that they fit memory blocks
    reg [15:0] cells_low  [0:2047];
    reg [15:0] cells_high [0:2047];
    reg [7:0]  font  [0:2047];        // 128 characters, 16 lines each
    initial begin
        $readmemh("rtl/video/font.hex", font);
        $readmemh("rtl/video/screen_low.hex", cells_low);
        $readmemh("rtl/video/screen_high.hex", cells_high);
    end

    wire [4:0]  row       = y[8:4];
    wire [11:0] cell_addr = {1'b0, row, 6'b0} + {3'b0, row, 4'b0} + x[9:3];    // row * 80 + column

    // Clock 1: which character is here?
    reg [15:0] read_low, read_high;
    reg        high_half;
    wire [15:0] cell_data = high_half ? read_high : read_low;
    reg [2:0]  x_1;
    reg [3:0]  y_1;
    always @(posedge write_clk)
        if (write && !write_addr[11]) cells_low[write_addr[10:0]] <= write_data;
    always @(posedge write_clk)
        if (write && write_addr[11]) cells_high[write_addr[10:0]] <= write_data;
    always @(posedge clk) begin
        read_low <= cells_low[cell_addr[10:0]];
        read_high <= cells_high[cell_addr[10:0]];
        high_half <= cell_addr[11];
        x_1       <= x[2:0];
        y_1       <= y[3:0];
    end

    // Clock 2: what does this line of that character look like?
    reg [7:0] line;
    reg [7:0] colours;
    reg [2:0] x_2;
    reg       reverse;
    always @(posedge clk) begin
        line    <= font[{cell_data[6:0], y_1}];
        colours <= cell_data[15:8];
        reverse <= cell_data[7];
        x_2     <= x_1;
    end

    // Clock 3: text colour or background colour? The left pixel is bit 7.
    wire [3:0] colour = (line[~x_2] ^ reverse) ? colours[3:0] : colours[7:4];
    always @(posedge clk) begin
        case (colour)
            4'd0:  {red, green, blue} <= 24'h000000;    // black
            4'd1:  {red, green, blue} <= 24'h1D2B53;    // navy
            4'd2:  {red, green, blue} <= 24'h008751;    // green
            4'd3:  {red, green, blue} <= 24'h008B8B;    // teal
            4'd4:  {red, green, blue} <= 24'hB02030;    // dark red
            4'd5:  {red, green, blue} <= 24'h7E2553;    // purple
            4'd6:  {red, green, blue} <= 24'hAB5236;    // brown
            4'd7:  {red, green, blue} <= 24'hC2C3C7;    // light grey
            4'd8:  {red, green, blue} <= 24'h5F574F;    // dark grey
            4'd9:  {red, green, blue} <= 24'h29ADFF;    // blue
            4'd10: {red, green, blue} <= 24'h00E436;    // bright green
            4'd11: {red, green, blue} <= 24'h40E0E0;    // cyan
            4'd12: {red, green, blue} <= 24'hFF4050;    // red
            4'd13: {red, green, blue} <= 24'hFF77A8;    // pink
            4'd14: {red, green, blue} <= 24'hFFEC27;    // yellow
            4'd15: {red, green, blue} <= 24'hFFFFFF;    // white
        endcase
    end

endmodule
