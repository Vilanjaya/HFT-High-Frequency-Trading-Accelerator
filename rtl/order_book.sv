// Order books for four symbols.
//
// Each side of a book has 1024 price levels, one cent apart, and stores the
// total number of shares at each level. Levels are numbered from the best
// possible price, so the best price is always the lowest level in use:
//   offers: level = cents above the base price
//   bids:   level = 1023 - cents above the base price
//
// "used" has one bit per level and "groups" has one bit per 32 levels.
// Finding the best price takes two look-ups, however far the price moved.
// A level with a 0 bit counts as empty, so clearing "groups" empties a side.
//
// The price arrives at least 4 bytes before the end of a message. The old
// quantity at that price is looked up during those bytes, so it is ready when
// order_valid says that the whole message was good.
module order_book (
    input  logic        clk,
    input  logic        rst,

    input  logic        price_ready,            // price, symbol and side are known
    input  logic [31:0] order_price,            // in 1/10000
    input  logic [1:0]  order_symbol,
    input  logic        order_side,             // 0 = bid, 1 = offer

    input  logic        order_valid,
    input  logic        order_priced,           // the price fits in order_price
    input  logic signed [24:0] order_change,    // shares added or removed
    input  logic        clear_bids,
    input  logic        clear_offers,
    input  logic        order_fault,
    input  logic        distrust_all,           // data was lost

    input  logic        base_write,
    input  logic [1:0]  base_symbol,
    input  logic [31:0] base_data,              // price of cent 0, in 1/10000

    // One result for every order_valid
    output logic        result_valid,
    output logic [1:0]  result_symbol,
    output logic        result_trusted,
    output logic        result_outside,         // price is not in the 1024 levels
    output logic        result_fault,

    // Best price of every symbol and side: index {symbol, side}
    output logic [3:0]  trusted,
    output logic [7:0]  best_valid,
    output logic [9:0]  best_level    [8],
    output logic [23:0] best_quantity [8],

    // Lets the screen read any level while the book is not busy
    input  logic        view_request,
    input  logic [12:0] view_address,           // {symbol, side, level}
    output logic        view_done,
    output logic [23:0] view_quantity
);

    logic [23:0] quantity [8192];
    logic [31:0] used     [256];
    logic [31:0] groups   [8];
    logic [31:0] base     [4];

    logic [2:0]  book;                          // {symbol, side}
    assign book = {order_symbol, order_side};

    always_ff @(posedge clk)
        if (base_write) base[base_symbol] <= base_data;

    // Position of the lowest 1 bit
    function automatic logic [4:0] lowest(input logic [31:0] bits);
        logic [7:0] any;
        logic [3:0] four;
        for (int i = 0; i < 8; i++) any[i] = |bits[4*i +: 4];
        casez (any)
            8'b???????1: lowest[4:2] = 3'd0;
            8'b??????10: lowest[4:2] = 3'd1;
            8'b?????100: lowest[4:2] = 3'd2;
            8'b????1000: lowest[4:2] = 3'd3;
            8'b???10000: lowest[4:2] = 3'd4;
            8'b??100000: lowest[4:2] = 3'd5;
            8'b?1000000: lowest[4:2] = 3'd6;
            default:     lowest[4:2] = 3'd7;
        endcase
        four = bits[{lowest[4:2], 2'b00} +: 4];
        lowest[1:0] = four[0] ? 2'd0 : four[1] ? 2'd1 : four[2] ? 2'd2 : 2'd3;
    endfunction

    // Memory: the data comes one clock after the address
    logic [12:0] address;
    logic [23:0] read_quantity;
    logic [31:0] read_used, new_used;
    logic        read_group;
    logic        store;
    logic [9:0]  level;
    logic signed [25:0] total;

    always_ff @(posedge clk) begin
        read_quantity <= quantity[address];
        if (store) quantity[{book, level}] <= total[23:0];
    end
    always_ff @(posedge clk) begin
        read_used <= used[address[12:5]];
        if (store) used[{book, level[9:5]}] <= new_used;
    end
    always_ff @(posedge clk) read_group <= groups[address[12:10]][address[9:5]];

    // Early look-up, one step per clock after price_ready.
    //
    // The price is a whole number of cents, so distance / 100 is exact.
    // Dividing by 4 drops two bits. Dividing by 25 is a multiplication by
    // 89129, because 25 * 89129 = 1 modulo 2^17. If the price was not a whole
    // number of cents, the answer is always 1024 or more.
    logic [4:1]  step;
    logic [32:0] distance;
    logic [16:0] cents;
    logic        far, outside;
    logic [23:0] old_quantity;
    logic [31:0] old_used;
    logic [9:0]  new_level;
    assign new_level = order_side ? cents[9:0] : ~cents[9:0];

    always_ff @(posedge clk) begin
        step     <= rst ? 4'd0 : {step[3:1], price_ready};
        distance <= {1'b0, order_price} - {1'b0, base[order_symbol]};

        cents <= 17'(distance[18:2] * 17'd89129);
        far   <= distance[32:19] != 0 || distance[1:0] != 0;

        if (step[2]) begin
            level   <= new_level;
            outside <= far || cents[16:10] != 0;
        end
        if (step[4]) begin
            old_quantity <= (read_group && read_used[level[4:0]]) ? read_quantity : 24'd0;
            old_used     <= read_group ? read_used : 32'd0;
        end
    end

    // Update the level, then find the best one
    typedef enum logic [2:0] {IDLE, WRITE, FIND_GROUP, READ_GROUP, SAVE, FIND_LEVEL, READ_LEVEL, FINISH} state_t;
    state_t state;

    logic [31:0] group_bits;                    // groups of the book being updated
    logic        update, fault, off_book, empty, too_big;
    logic        total_zero, others_used;       // others_used: more levels in the same group
    logic [31:0] group_levels, level_group;
    assign too_big = total[25:24] != 0;         // also true when it is negative
    assign store   = state == WRITE && update && !too_big;

    always_comb begin
        new_used = old_used;
        new_used[level[4:0]] = !total_zero;
    end

    // a + b is 0 exactly when a ^ b equals (a | b) << 1. This needs no carry chain.
    logic signed [25:0] old_total, change;
    assign old_total = $signed({2'b00, old_quantity});
    assign change    = 26'(order_change);

    // The screen may read when nothing else needs the memory
    logic [2:0] view_step;
    logic       view_start;
    assign view_start = view_request && view_step == 0 && !view_done && state == IDLE &&
                        !order_valid && !price_ready && step == 0;

    always_ff @(posedge clk) begin
        view_step <= rst ? 3'd0 : {view_step[1:0], view_start};
        view_done <= !rst && view_step[1];
        if (view_step[1])
            view_quantity <= (read_group && read_used[view_address[4:0]]) ? read_quantity : 24'd0;
    end

    always_ff @(posedge clk) begin
        if (step[2])                  address      <= {book, new_level};
        else if (state == FIND_GROUP) address      <= {book, lowest(group_bits), 5'd0};
        else if (state == FIND_LEVEL) address[4:0] <= lowest(group_levels);
        else if (view_start)          address      <= view_address;
    end

    always_ff @(posedge clk) begin
        result_valid <= 1'b0;

        if (rst) begin
            state      <= IDLE;
            trusted    <= 4'b0000;
            best_valid <= 8'd0;
            for (int i = 0; i < 8; i++) groups[i] <= 32'd0;
        end else begin
            case (state)
                IDLE: if (order_valid) begin
                    total          <= old_total + change;
                    total_zero     <= (old_total ^ change) == ((old_total | change) << 1);
                    level_group    <= 32'd1 << level[9:5];
                    others_used    <= (old_used & ~(32'd1 << level[4:0])) != 0;
                    update         <= !order_fault && !clear_bids && !clear_offers && order_priced && !outside;
                    off_book       <= !order_fault && !clear_bids && !clear_offers && (!order_priced || outside);
                    fault          <= order_fault;
                    group_bits     <= groups[book];
                    result_symbol  <= order_symbol;
                    result_trusted <= (trusted[order_symbol] || (clear_bids && clear_offers)) && !order_fault;

                    if (order_fault)                     trusted[order_symbol] <= 1'b0;
                    else if (clear_bids && clear_offers) trusted[order_symbol] <= 1'b1;

                    if (clear_bids) begin
                        groups[{order_symbol, 1'b0}]     <= 32'd0;
                        best_valid[{order_symbol, 1'b0}] <= 1'b0;
                    end
                    if (clear_offers) begin
                        groups[{order_symbol, 1'b1}]     <= 32'd0;
                        best_valid[{order_symbol, 1'b1}] <= 1'b0;
                    end
                    if (clear_bids || clear_offers) group_bits <= 32'd0;
                    state <= WRITE;
                end

                WRITE: begin
                    if (store)
                        group_bits <= (group_bits & ~level_group) |
                                      ((others_used || !total_zero) ? level_group : 32'd0);
                    if (update && too_big) begin
                        fault                  <= 1'b1;
                        result_trusted         <= 1'b0;
                        trusted[result_symbol] <= 1'b0;
                    end
                    state <= FIND_GROUP;
                end

                FIND_GROUP: begin
                    groups[book] <= group_bits;
                    empty        <= group_bits == 0;
                    state        <= READ_GROUP;
                end
                READ_GROUP: state <= SAVE;
                SAVE: begin
                    group_levels <= read_used;
                    state        <= FIND_LEVEL;
                end
                FIND_LEVEL: state <= READ_LEVEL;
                READ_LEVEL: state <= FINISH;

                default: begin
                    best_valid[book]    <= !empty;
                    best_level[book]    <= address[9:0];
                    best_quantity[book] <= read_quantity;
                    result_valid        <= 1'b1;
                    result_outside      <= off_book;
                    result_fault        <= fault;
                    state               <= IDLE;
                end
            endcase

            if (distrust_all) trusted <= 4'b0000;
        end
    end

endmodule
