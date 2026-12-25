// Picks the fields the order book needs out of each message body.
module message_decoder (
    input  logic        clk,
    input  logic        rst,

    input  logic        in_valid,
    input  logic [7:0]  in_data,
    input  logic        in_body,
    input  logic [15:0] offset,
    input  logic [15:0] template_id,
    input  logic        message_end,
    input  logic        drop,

    // The 64-bit security ID of each symbol, one byte at a time
    input  logic        id_write,
    input  logic [4:0]  id_address,     // {symbol, byte}
    input  logic [7:0]  id_data,

    // Known before the message ends, and stay the same until the next message
    output logic        price_ready,    // one clock pulse
    output logic [31:0] order_price,
    output logic [1:0]  order_symbol,
    output logic        order_side,     // 0 = bid, 1 = offer

    // Two clocks after the last byte of a message about one of the symbols
    output logic        order_valid,
    output logic        order_priced,   // the price fits in order_price
    output logic signed [24:0] order_change,    // shares added or removed
    output logic        clear_bids,
    output logic        clear_offers,
    output logic        order_fault,    // the message makes no sense
    output logic        too_short       // a message we need has fields missing
);

    localparam logic [15:0] EMPTY_BOOK  = 16'd9;
    localparam logic [15:0] ORDER       = 16'd50;
    localparam logic [15:0] DELETE      = 16'd51;
    localparam logic [15:0] MASS_DELETE = 16'd52;

    localparam logic [7:0] NEW         = 8'd0;
    localparam logic [7:0] CHANGE      = 8'd1;
    localparam logic [7:0] DELETE_THRU = 8'd3;

    logic [7:0]  ids [4][8];
    logic [3:0]  match;
    logic [7:0]  action, side;
    logic [23:0] size, old_size;
    logic        price_high, size_high, old_size_high;    // the upper bytes are not all zero
    logic        long_enough, ended;

    always_ff @(posedge clk)
        if (id_write) ids[id_address[4:3]][id_address[2:0]] <= id_data;

    // Which field is this byte part of?
    logic       in_price, in_size, in_old_size;
    logic [2:0] position;
    logic [15:0] last_offset;
    always_comb begin
        in_price    = 1'b0;
        in_size     = 1'b0;
        in_old_size = 1'b0;
        last_offset = 16'd0;
        position    = offset[2:0] - 3'd4;
        case (template_id)
            ORDER: begin
                in_price    = offset >= 12 && offset < 20;
                in_size     = offset >= 20 && offset < 28;
                in_old_size = offset >= 64 && offset < 72;
                if (in_old_size) position = offset[2:0];
                last_offset = 16'd71;
            end
            DELETE: begin
                in_size     = offset >= 16 && offset < 24;
                in_price    = offset >= 44 && offset < 52;
                if (in_size) position = offset[2:0];
                last_offset = 16'd51;
            end
            MASS_DELETE: last_offset = 16'd10;
            EMPTY_BOOK:  last_offset = 16'd7;
            default: ;
        endcase
    end

    always_ff @(posedge clk) begin
        ended       <= message_end && !drop && !rst;
        price_ready <= in_valid && in_body && in_price && position == 3 && match != 0 && !drop && !rst;

        if (in_valid && in_body) begin
            if (offset == 0) begin
                price_high    <= 1'b0;
                size_high     <= 1'b0;
                old_size_high <= 1'b0;
            end
            if (offset < 8)
                for (int i = 0; i < 4; i++)
                    match[i] <= (offset == 0 || match[i]) && in_data == ids[i][offset[2:0]];

            if (offset == 9)  action <= in_data;
            if (offset == 10) side   <= in_data;

            if (in_price) begin
                if (position < 4) order_price[8 * position[1:0] +: 8] <= in_data;
                else if (in_data != 0) price_high <= 1'b1;
            end
            if (in_size) begin
                if (position < 3) size[8 * position[1:0] +: 8] <= in_data;
                else if (in_data != 0) size_high <= 1'b1;
            end
            if (in_old_size) begin
                if (position < 3) old_size[8 * position[1:0] +: 8] <= in_data;
                else if (in_data != 0) old_size_high <= 1'b1;
            end
        end

        if (message_end) long_enough <= in_body && offset >= last_offset;
    end

    logic wanted, good_side, bad_size, bad_change;
    always_comb begin
        wanted     = template_id inside {ORDER, DELETE, MASS_DELETE, EMPTY_BOOK};
        good_side  = side == "0" || side == "1";
        bad_size   = size == 0 || size_high;
        bad_change = action == CHANGE ? old_size == 0 || old_size_high : action != NEW;

        order_symbol = {match[3] | match[2], match[3] | match[1]};
        order_side   = side[0];
    end

    always_ff @(posedge clk) begin
        too_short    <= ended && wanted && !long_enough && !rst;
        order_valid  <= ended && wanted && long_enough && match != 0 && !rst;
        order_priced <= !price_high;
        clear_bids   <= 1'b0;
        clear_offers <= 1'b0;
        order_change <= 25'sd0;
        case (template_id)
            ORDER: begin
                order_change <= $signed({1'b0, size}) - (action == CHANGE ? $signed({1'b0, old_size}) : 25'sd0);
                order_fault  <= !good_side || bad_size || bad_change;
            end
            DELETE: begin
                order_change <= -$signed({1'b0, size});
                order_fault  <= !good_side || bad_size;
            end
            MASS_DELETE: begin
                clear_bids   <= side == "0" && action == DELETE_THRU;
                clear_offers <= side == "1" && action == DELETE_THRU;
                order_fault  <= !good_side || action != DELETE_THRU;
            end
            default: begin
                clear_bids   <= 1'b1;
                clear_offers <= 1'b1;
                order_fault  <= 1'b0;
            end
        endcase
    end

endmodule
