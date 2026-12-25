// Keeps the numbers on the screen up to date. The labels never change and
// are already in the text screen memory (see tools/make_screen.py).
module screen_writer (
    input  logic        clk,
    input  logic        rst,

    input  logic [1:0]  selected,           // the symbol shown in the price list

    input  logic        setting_write,
    input  logic [1:0]  setting_symbol,
    input  logic [4:0]  setting_byte,
    input  logic [7:0]  setting_data,

    input  logic [3:0]  trusted,
    input  logic [7:0]  best_valid,
    input  logic [9:0]  best_level    [8],
    input  logic [23:0] best_quantity [8],

    input  logic [23:0] packets,
    input  logic [23:0] messages,
    input  logic [23:0] updates,
    input  logic [23:0] damaged,
    input  logic [23:0] missed,
    input  logic [23:0] repeats,
    input  logic [7:0]  shortest_delay,
    input  logic [7:0]  longest_delay,

    output logic        view_request,
    output logic [12:0] view_address,
    input  logic        view_done,
    input  logic [23:0] view_quantity,

    output logic        cell_write,
    output logic [11:0] cell_address,       // row * 80 + column
    output logic [15:0] cell_data
);

    localparam logic [3:0] WHITE = 4'd15, GREEN = 4'd10, RED = 4'd12, YELLOW = 4'd14;

    typedef enum logic [1:0] {SYMBOLS, COUNTERS, PRICES} area_t;
    typedef enum logic [2:0] {BLANK, NUMBER, PRICE, NAME, STATUS, BAR} style_t;
    typedef enum logic [2:0] {CHOOSE, ADD_ROW, ADD_BASE, LOOK_UP, READ_LEVEL, CONVERT, DRAW, NEXT} state_t;

    logic [7:0]  names [4][8];
    logic [23:0] base  [4];                 // in cents

    always_ff @(posedge clk) if (setting_write) begin
        if (setting_byte >= 12 && setting_byte < 15)
            base[setting_symbol][8 * (setting_byte - 5'd12) +: 8] <= setting_data;
        if (setting_byte >= 15)
            names[setting_symbol][3'(setting_byte - 5'd15)] <= setting_data;
    end

    // Which number is being drawn
    state_t     state;
    area_t      area;
    logic [3:0] row;
    logic [2:0] field;
    logic [4:0] step;

    style_t      style;
    logic [23:0] value;
    logic [31:0] digits;
    logic [3:0]  colour;
    logic [11:0] address;
    logic        started;                   // a digit other than 0 has been drawn

    logic [1:0]  symbol;
    logic        side, in_range;
    logic        level_valid;
    logic [10:0] level;
    logic [9:0]  bid_level, offer_level;
    logic [23:0] level_price, base_price, spread;

    // In the price list, rows 0 to 7 are offers (best at the bottom) and 8 to 15 are bids
    always_comb begin
        symbol = (area == PRICES) ? selected : row[1:0];
        side   = (area == PRICES) ? !row[3] : (field == 3 || field == 4);
    end

    function automatic logic [11:0] at(input int r, input int c);
        return 12'(r * 80 + c);
    endfunction

    logic [11:0] row_address;
    assign row_address = {2'd0, row, 6'd0} + {4'd0, row, 4'd0};

    logic [11:0] longest_ns;                // 15.87 ns per clock
    logic        any_missed, any_damaged, no_updates;
    always_ff @(posedge clk) begin
        longest_ns  <= 12'(({longest_delay, 7'd0} - 15'(longest_delay) + 15'd4) >> 3);
        any_missed  <= missed != 0;
        any_damaged <= damaged != 0;
        no_updates  <= updates == 0;
    end

    style_t      next_style;
    logic [23:0] next_value;
    logic [3:0]  next_colour;
    logic [11:0] next_address;
    always_comb begin
        next_style   = NUMBER;
        next_value   = 24'd0;
        next_colour  = WHITE;
        next_address = 12'd0;
        case (area)
            SYMBOLS: begin
                next_address = at(5, 1) + row_address + 12'(10 * field);
                case (field)
                    3'd0: next_style = NAME;
                    3'd1: begin next_value = best_quantity[{symbol, 1'b0}]; next_colour = GREEN; end
                    3'd2: begin next_value = level_price; next_style = PRICE; next_colour = GREEN; end
                    3'd3: begin next_value = level_price; next_style = PRICE; next_colour = RED; end
                    3'd4: begin next_value = best_quantity[{symbol, 1'b1}]; next_colour = RED; end
                    3'd5: begin
                        next_value = spread;
                        next_style = PRICE;
                        if (spread[23]) next_style = BLANK;
                    end
                    default: begin next_style = STATUS; next_colour = trusted[symbol] ? GREEN : YELLOW; end
                endcase
                if (field >= 1 && field <= 4 && !level_valid) next_style = BLANK;
                if (field == 5 && (!best_valid[{symbol, 1'b0}] || !best_valid[{symbol, 1'b1}])) next_style = BLANK;
            end
            COUNTERS: begin
                next_address = at(13, 69) + row_address;
                case (row)
                    4'd0: next_value = packets;
                    4'd1: next_value = messages;
                    4'd2: next_value = updates;
                    4'd3: next_value = repeats;
                    4'd4: next_value = missed;
                    4'd5: next_value = damaged;
                    4'd8: next_value = 24'(shortest_delay);
                    4'd9: next_value = 24'(longest_delay);
                    4'd10: next_value = 24'(longest_ns);
                    default: next_style = BLANK;
                endcase
                if (row == 4 || row == 5) next_colour = (row[0] ? any_damaged : any_missed) ? YELLOW : WHITE;
                if (row >= 8 && no_updates) next_style = BLANK;
            end
            default: begin
                next_colour  = side ? RED : GREEN;
                next_address = at(13, 1) + row_address + 12'(10 * field);
                next_value   = (field == 0) ? level_price : value;
                next_style   = (field == 0) ? PRICE : (field == 1) ? NUMBER : BAR;
                if (!in_range) next_style = BLANK;
            end
        endcase
    end

    // Length of the bar: one more cell each time the quantity doubles
    logic [4:0] bar_length;
    always_comb begin
        bar_length = 5'd0;
        for (int i = 0; i < 24; i++)
            if (value[i]) bar_length = 5'(i + 1);
    end

    // Two decimal digits are doubled together with everything above them
    logic [31:0] adjusted;
    always_comb
        for (int i = 0; i < 8; i++)
            adjusted[4*i +: 4] = (digits[4*i +: 4] >= 5) ? digits[4*i +: 4] + 4'd3 : digits[4*i +: 4];

    logic [1:0] drawn_symbol;
    always_ff @(posedge clk) drawn_symbol <= symbol;

    logic [7:0] letter;
    logic       take_digit, reverse;
    always_comb begin
        reverse    = 1'b0;
        letter     = " ";
        take_digit = 1'b0;
        case (style)
            NUMBER: take_digit = step != 0;
            PRICE:  take_digit = step != 6;
            NAME:   letter = (step == 0) ? ((drawn_symbol == selected) ? ">" : " ") : names[drawn_symbol][3'(step - 5'd1)];
            STATUS: letter = trusted[drawn_symbol] ? 8'(72'("LIVE     ") >> (8 * (4'd8 - step[3:0])))
                                             : 8'(72'("WAITING  ") >> (8 * (4'd8 - step[3:0])));
            BAR:    reverse = step < bar_length;
            default: ;
        endcase
        if (style == PRICE && step == 6) letter = ".";
        if (take_digit && (digits[31:28] != 0 || started || step == 8 || (style == PRICE && step >= 5)))
            letter = {4'h3, digits[31:28]};
    end

    assign view_request = state == READ_LEVEL && !view_done;
    always_ff @(posedge clk) view_address <= {symbol, side, level[9:0]};

    always_ff @(posedge clk) begin
        cell_write   <= state == DRAW;
        cell_address <= address;
        cell_data    <= {4'd0, colour, reverse, letter[6:0]};

        if (rst) begin
            state <= CHOOSE;
            area  <= SYMBOLS;
            row   <= 4'd0;
            field <= 3'd0;
        end else begin
            case (state)
                CHOOSE: begin
                    level       <= {1'b0, best_level[{symbol, side}]};
                    level_valid <= best_valid[{symbol, side}];
                    bid_level   <= ~best_level[{symbol, 1'b0}];
                    offer_level <= best_level[{symbol, 1'b1}];
                    base_price  <= base[symbol];
                    state       <= ADD_ROW;
                end
                ADD_ROW: begin
                    if (area == PRICES) level <= level + {8'd0, side ? ~row[2:0] : row[2:0]};
                    spread <= 24'(offer_level) - 24'(bid_level);
                    state  <= ADD_BASE;
                end
                ADD_BASE: begin
                    level_price <= base_price + 24'(side ? level[9:0] : 10'(~level[9:0]));
                    in_range    <= level_valid && !level[10];
                    state       <= (area == PRICES && field == 1) ? READ_LEVEL : LOOK_UP;
                end
                READ_LEVEL: if (view_done) begin
                    value <= view_quantity;
                    state <= LOOK_UP;
                end
                LOOK_UP: begin
                    style   <= next_style;
                    value   <= next_value;
                    colour  <= next_colour;
                    address <= next_address;
                    digits  <= 32'd0;
                    started <= 1'b0;
                    step    <= 5'd0;
                    state   <= (next_style == NUMBER || next_style == PRICE) ? CONVERT : DRAW;
                end
                CONVERT: begin
                    digits <= {adjusted[30:0], value[23]};
                    value  <= {value[22:0], value[23]};     // back to where it started after 24 steps
                    step   <= step + 5'd1;
                    if (step == 5'd23) begin
                        step  <= 5'd0;
                        state <= DRAW;
                    end
                end
                DRAW: begin
                    address <= address + 12'd1;
                    step    <= step + 5'd1;
                    if (take_digit) begin
                        digits  <= digits << 4;
                        started <= started || digits[31:28] != 0;
                    end
                    if (step == ((area == PRICES && field == 2) ? 5'd23 : 5'd8)) state <= NEXT;
                end
                default: begin
                    state <= CHOOSE;
                    field <= field + 3'd1;
                    if (area == COUNTERS || (area == SYMBOLS && field == 6) || (area == PRICES && field == 2)) begin
                        field <= 3'd0;
                        row   <= row + 4'd1;
                        if (area == SYMBOLS && row == 3)        begin row <= 4'd0; area <= COUNTERS; end
                        else if (area == COUNTERS && row == 10) begin row <= 4'd0; area <= PRICES; end
                        else if (area == PRICES && row == 15)   area <= SYMBOLS;
                    end
                end
            endcase
        end
    end

endmodule
