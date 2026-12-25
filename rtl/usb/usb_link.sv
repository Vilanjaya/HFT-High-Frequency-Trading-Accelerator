// Connects the market core to the PC through the USB serial port.
//
// The PC sends a batch: each packet with its length in front (2 bytes, low
// byte first), then a length of 0. The batch is stored, then played into the
// core at one byte per clock, because the serial port itself is much slower
// than a network. The reply is 16 bytes per book update and a 24 byte summary.
//
// A length of FFFF starts a setting: symbol number, security ID (8 bytes),
// base price (4), base price in cents (3), name (8). Symbol 255 clears everything.
module usb_link #(
    parameter CLOCKS_PER_BIT = 63
) (
    input  logic        clk,
    input  logic        rst,
    input  logic        uart_rx,
    output logic        uart_tx,

    output logic        core_reset,
    output logic        out_valid,
    output logic [7:0]  out_data,
    output logic        out_last,

    output logic        setting_write,
    output logic [1:0]  setting_symbol,
    output logic [4:0]  setting_byte,       // 0 to 22, in the order listed above
    output logic [7:0]  setting_data,

    input  logic         result_valid,
    input  logic [127:0] result_record,
    input  logic [159:0] summary
);

    localparam int IDLE_LIMIT = 1 << 22;    // 67 ms without a byte ends a broken batch

    logic       rx_valid, tx_send, tx_busy;
    logic [7:0] rx_data, tx_data;

    uart_rx #(.CLOCKS_PER_BIT(CLOCKS_PER_BIT)) receiver (
        .clk(clk), .reset(rst), .rx(uart_rx), .valid(rx_valid), .data(rx_data));
    uart_tx #(.CLOCKS_PER_BIT(CLOCKS_PER_BIT)) sender (
        .clk(clk), .reset(rst), .send(tx_send), .data(tx_data), .busy(tx_busy), .tx(uart_tx));

    // Receive a batch into the buffer
    typedef enum logic [2:0] {LENGTH_LOW, LENGTH_HIGH, DATA, SETTING, REPLYING} receive_t;
    receive_t receive;

    logic [7:0]  buffer [4096];
    logic [12:0] write_address;
    logic [15:0] length;
    logic [4:0]  setting_count;
    logic [22:0] quiet;
    logic        start, reply_done, too_long;
    logic        store;

    logic full;
    assign full  = write_address[12];
    assign store = rx_valid && (receive == LENGTH_LOW || receive == LENGTH_HIGH || receive == DATA);

    always_ff @(posedge clk)
        if (store && !full) buffer[write_address[11:0]] <= rx_data;

    always_ff @(posedge clk) begin
        start         <= 1'b0;
        core_reset    <= rst;
        setting_write <= 1'b0;

        quiet <= (rx_valid || receive == REPLYING) ? 23'd0 : quiet + 23'd1;
        if (store && !full) write_address <= write_address + 13'd1;
        if (store && full)  too_long      <= 1'b1;

        if (rst || quiet == IDLE_LIMIT) begin
            receive       <= LENGTH_LOW;
            write_address <= 13'd0;
            too_long      <= 1'b0;
            quiet         <= 23'd0;
        end else if (receive == REPLYING) begin
            write_address <= 13'd0;
            too_long      <= 1'b0;
            if (reply_done) receive <= LENGTH_LOW;
        end else if (rx_valid) begin
            case (receive)
                LENGTH_LOW: begin
                    length[7:0] <= rx_data;
                    receive     <= LENGTH_HIGH;
                end
                LENGTH_HIGH: begin
                    length[15:8] <= rx_data;
                    if ({rx_data, length[7:0]} == 16'h0000) begin
                        start   <= 1'b1;
                        receive <= REPLYING;
                    end else if ({rx_data, length[7:0]} == 16'hFFFF) begin
                        setting_count <= 5'd31;
                        write_address <= 13'd0;
                        receive       <= SETTING;
                    end else begin
                        receive <= DATA;
                    end
                end
                DATA: begin
                    length <= length - 16'd1;
                    if (length == 16'd1) receive <= LENGTH_LOW;
                end
                SETTING: begin
                    setting_count <= setting_count + 5'd1;
                    if (setting_count == 5'd31) begin
                        setting_symbol <= rx_data[1:0];
                        if (rx_data == 8'hFF) begin
                            core_reset <= 1'b1;
                            receive    <= LENGTH_LOW;
                        end
                    end else begin
                        setting_write <= 1'b1;
                        setting_byte  <= setting_count;
                        setting_data  <= rx_data;
                        if (setting_count == 5'd22) receive <= LENGTH_LOW;
                    end
                end
                default: ;
            endcase
        end
    end

    // Play the batch, then send the reply
    typedef enum logic [2:0] {WAIT, FETCH, SIZE_LOW, SIZE_HIGH, PLAY, SETTLE, SEND_RESULTS, SEND_SUMMARY} play_t;
    play_t play;

    logic [11:0] read_address;
    logic [7:0]  read_data;
    logic [15:0] remaining;
    logic [4:0]  settle_count;

    logic [31:0]  records [512];
    logic [95:0]  record_rest;
    logic [31:0]  record_word;
    logic [1:0]   words_left;
    logic [9:0]   words_stored, words_sent;
    logic         lost_results, refused;
    logic [31:0]  read_record;
    logic [4:0]   byte_number;
    logic         ready;
    logic [191:0] summary_bytes;

    always_ff @(posedge clk) begin
        out_valid <= play == PLAY && !rst;
        out_data  <= read_data;
        out_last  <= remaining == 16'd1;
    end

    always_ff @(posedge clk) read_data <= buffer[read_address];

    // Each result is stored as four 32-bit words
    logic write_record;
    assign write_record = (result_valid || words_left != 0) && !words_stored[9];
    assign record_word  = result_valid ? result_record[31:0] : record_rest[31:0];
    always_ff @(posedge clk) begin
        if (write_record) records[words_stored[8:0]] <= record_word;
        read_record <= records[words_sent[8:0]];
    end

    assign summary_bytes = {summary, 7'd0, refused, 7'd0, lost_results, words_stored[9:2], 8'h5A};
    assign tx_data = (play == SEND_RESULTS) ? read_record[8 * byte_number[1:0] +: 8]
                                            : summary_bytes[8 * byte_number +: 8];
    assign tx_send = (play == SEND_RESULTS || play == SEND_SUMMARY) && ready && !tx_busy;

    always_ff @(posedge clk) begin
        reply_done <= 1'b0;
        ready      <= 1'b1;

        if (result_valid) begin
            record_rest <= result_record[127:32];
            words_left  <= 2'd3;
        end else if (words_left != 0) begin
            record_rest <= record_rest >> 32;
            words_left  <= words_left - 2'd1;
        end
        if (write_record) words_stored <= words_stored + 10'd1;
        if (result_valid && words_stored[9]) lost_results <= 1'b1;

        if (rst) begin
            play       <= WAIT;
            words_left <= 2'd0;
        end else begin
            case (play)
                WAIT: begin
                    read_address <= 12'd0;
                    settle_count <= 5'd0;
                    byte_number  <= 5'd0;
                    words_sent   <= 10'd0;
                    if (start) begin
                        words_stored <= 10'd0;
                        lost_results <= 1'b0;
                        refused      <= too_long;
                        play         <= too_long ? SEND_SUMMARY : FETCH;
                    end
                end
                FETCH: begin
                    read_address <= read_address + 12'd1;
                    play         <= SIZE_LOW;
                end
                SIZE_LOW: begin
                    read_address   <= read_address + 12'd1;
                    remaining[7:0] <= read_data;
                    play           <= SIZE_HIGH;
                end
                SIZE_HIGH: begin
                    read_address    <= read_address + 12'd1;
                    remaining[15:8] <= read_data;
                    play            <= ({read_data, remaining[7:0]} == 16'd0) ? SETTLE : PLAY;
                end
                PLAY: begin
                    read_address <= read_address + 12'd1;
                    remaining    <= remaining - 16'd1;
                    if (remaining == 16'd1) play <= SIZE_LOW;
                end
                SETTLE: begin
                    settle_count <= settle_count + 5'd1;
                    if (settle_count == 5'd31) play <= (words_stored != 0) ? SEND_RESULTS : SEND_SUMMARY;
                end
                SEND_RESULTS: if (tx_send) begin
                    ready       <= 1'b0;            // the next word takes a clock to read
                    byte_number <= byte_number + 5'd1;
                    if (byte_number[1:0] == 2'd3) begin
                        words_sent  <= words_sent + 10'd1;
                        byte_number <= 5'd0;
                        if (words_sent + 10'd1 == words_stored) play <= SEND_SUMMARY;
                    end
                end
                SEND_SUMMARY: if (tx_send) begin
                    byte_number <= byte_number + 5'd1;
                    if (byte_number == 5'd23) begin
                        reply_done <= 1'b1;
                        play       <= WAIT;
                    end
                end
            endcase
        end
    end

endmodule
