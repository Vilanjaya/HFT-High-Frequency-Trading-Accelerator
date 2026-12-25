// Counts through every pixel of a 640x480 frame, including the hidden
// blanking area around it where the sync pulses go.
module video_timing (
    input  wire       clk,
    input  wire       reset,
    output reg  [9:0] x,
    output reg  [9:0] y,
    output wire       hsync,        // active low in this video mode
    output wire       vsync,        // active low in this video mode
    output wire       visible,
    output wire       frame_start   // high for one clock at the top left pixel
);

    localparam H_VISIBLE = 640, H_FRONT = 16, H_SYNC = 96, H_TOTAL = 800;
    localparam V_VISIBLE = 480, V_FRONT = 10, V_SYNC = 2,  V_TOTAL = 525;

    always @(posedge clk) begin
        if (reset) begin
            x <= 0;
            y <= 0;
        end else if (x == H_TOTAL - 1) begin
            x <= 0;
            y <= (y == V_TOTAL - 1) ? 10'd0 : y + 1'b1;
        end else begin
            x <= x + 1'b1;
        end
    end

    assign visible     = (x < H_VISIBLE) && (y < V_VISIBLE);
    assign hsync       = ~(x >= H_VISIBLE + H_FRONT && x < H_VISIBLE + H_FRONT + H_SYNC);
    assign vsync       = ~(y >= V_VISIBLE + V_FRONT && y < V_VISIBLE + V_FRONT + V_SYNC);
    assign frame_start = (x == 0) && (y == 0);

endmodule
