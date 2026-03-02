-- uart_tx_8n1.vhd
--
-- Simple 8N1 UART transmitter.
-- Data is sampled on the rising edge of 'send'; one byte is sent per
-- assertion of send (must be a single-cycle pulse while busy = '0').
--
-- CLK_HZ / BAUD must be >= 1.  For CLK_HZ=50000000, BAUD=921600:
--   CLKS_PER_BIT = 54  (0.46 % baud-rate error, well within spec).

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart_tx_8n1 is
  generic (
    CLK_HZ : integer := 50000000;
    BAUD   : integer := 115200
  );
  port (
    clk     : in  std_logic;
    rst     : in  std_logic;
    send    : in  std_logic;
    data_in : in  std_logic_vector(7 downto 0);
    busy    : out std_logic;
    tx      : out std_logic
  );
end entity;

architecture rtl of uart_tx_8n1 is

  constant CLKS_PER_BIT : integer := CLK_HZ / BAUD;

  type state_t is (IDLE, START, DATA, STOP);
  signal state   : state_t := IDLE;

  signal bit_cnt : integer range 0 to 7              := 0;
  signal clk_cnt : integer range 0 to CLKS_PER_BIT-1 := 0;
  signal shreg   : std_logic_vector(7 downto 0)      := (others => '0');
  signal tx_r    : std_logic := '1';
  signal busy_r  : std_logic := '0';

begin

  tx   <= tx_r;
  busy <= busy_r;

  process(clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        state   <= IDLE;
        tx_r    <= '1';
        busy_r  <= '0';
        bit_cnt <= 0;
        clk_cnt <= 0;

      else
        case state is

          when IDLE =>
            tx_r    <= '1';
            busy_r  <= '0';
            clk_cnt <= 0;
            bit_cnt <= 0;
            if send = '1' then
              shreg  <= data_in;
              busy_r <= '1';
              state  <= START;
            end if;

          when START =>
            tx_r <= '0';   -- start bit
            if clk_cnt = CLKS_PER_BIT-1 then
              clk_cnt <= 0;
              state   <= DATA;
              bit_cnt <= 0;
            else
              clk_cnt <= clk_cnt + 1;
            end if;

          when DATA =>
            tx_r <= shreg(bit_cnt);   -- LSB first
            if clk_cnt = CLKS_PER_BIT-1 then
              clk_cnt <= 0;
              if bit_cnt = 7 then
                state <= STOP;
              else
                bit_cnt <= bit_cnt + 1;
              end if;
            else
              clk_cnt <= clk_cnt + 1;
            end if;

          when STOP =>
            tx_r <= '1';   -- stop bit
            if clk_cnt = CLKS_PER_BIT-1 then
              clk_cnt <= 0;
              state   <= IDLE;
            else
              clk_cnt <= clk_cnt + 1;
            end if;

        end case;
      end if;
    end if;
  end process;

end architecture;
