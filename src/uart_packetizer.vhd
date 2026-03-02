-- uart_packetizer.vhd
--
-- Decimates the ~64 kHz sample stream and sends framed packets over UART.
--
-- Packet format (10 bytes total):
--   Byte 0 : 0xAA  (sync)
--   Byte 1 : x_in(23 downto 16)   -- raw signed sample, big-endian
--   Byte 2 : x_in(15 downto 8)
--   Byte 3 : x_in(7  downto 0)
--   Byte 4 : sumsq(31 downto 24)  -- low 32 bits of 64-bit sumsq, big-endian
--   Byte 5 : sumsq(23 downto 16)
--   Byte 6 : sumsq(15 downto 8)
--   Byte 7 : sumsq(7  downto 0)
--   Byte 8 : valid_full flag (0x00 or 0x01)
--   Byte 9 : checksum (XOR of bytes 1..8)
--
-- Decimation: one packet every DECIMATE samples.
-- DECIMATE=7 at ~64 kHz => ~9143 packets/s => ~91 430 bytes/s.
-- 921600 baud (8N1) => 92 160 bytes/s, so there is adequate headroom.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart_packetizer is
  generic (
    DECIMATE : integer := 7   -- send 1 packet per DECIMATE samples
  );
  port (
    clk        : in  std_logic;
    rst        : in  std_logic;
    -- sample interface
    sample_en  : in  std_logic;
    x_in       : in  signed(23 downto 0);
    sumsq_in   : in  unsigned(63 downto 0);
    valid_full : in  std_logic;
    -- UART TX interface
    tx_busy    : in  std_logic;
    tx_send    : out std_logic;
    tx_data    : out std_logic_vector(7 downto 0)
  );
end entity;

architecture rtl of uart_packetizer is

  signal dec_cnt   : integer range 0 to DECIMATE-1 := 0;
  signal byte_idx  : integer range 0 to 10         := 0;
  signal sending   : std_logic := '0';
  signal tx_send_r : std_logic := '0';

  -- Latched copies of sample data (captured at decimation trigger)
  signal x_lat  : std_logic_vector(23 downto 0) := (others => '0');
  signal sq_lat : std_logic_vector(31 downto 0) := (others => '0');
  signal vf_lat : std_logic := '0';

begin

  tx_send <= tx_send_r;

  process(clk)
    variable chk : std_logic_vector(7 downto 0);
  begin
    if rising_edge(clk) then
      if rst = '1' then
        dec_cnt   <= 0;
        byte_idx  <= 0;
        sending   <= '0';
        tx_send_r <= '0';
        tx_data   <= (others => '0');
      else
        -- Default: deassert send strobe every cycle
        tx_send_r <= '0';

        -- Decimation counter; only start a new packet when the previous one
        -- has finished (sending = '0') so we never overflow the UART.
        if sample_en = '1' and sending = '0' then
          if dec_cnt = DECIMATE-1 then
            dec_cnt  <= 0;
            -- Latch sample data and kick off packet transmission
            x_lat    <= std_logic_vector(x_in);
            sq_lat   <= std_logic_vector(sumsq_in(31 downto 0));
            vf_lat   <= valid_full;
            sending  <= '1';
            byte_idx <= 0;
          else
            dec_cnt <= dec_cnt + 1;
          end if;
        end if;

        -- Packet transmit state machine
        -- Advance one byte per clock when the UART is free and we haven't
        -- just issued a send strobe (tx_send_r = '0' avoids double-firing).
        if sending = '1' and tx_busy = '0' and tx_send_r = '0' then
          case byte_idx is
            when 0 =>
              tx_data   <= x"AA";
              tx_send_r <= '1';
              byte_idx  <= 1;
            when 1 =>
              tx_data   <= x_lat(23 downto 16);
              tx_send_r <= '1';
              byte_idx  <= 2;
            when 2 =>
              tx_data   <= x_lat(15 downto 8);
              tx_send_r <= '1';
              byte_idx  <= 3;
            when 3 =>
              tx_data   <= x_lat(7 downto 0);
              tx_send_r <= '1';
              byte_idx  <= 4;
            when 4 =>
              tx_data   <= sq_lat(31 downto 24);
              tx_send_r <= '1';
              byte_idx  <= 5;
            when 5 =>
              tx_data   <= sq_lat(23 downto 16);
              tx_send_r <= '1';
              byte_idx  <= 6;
            when 6 =>
              tx_data   <= sq_lat(15 downto 8);
              tx_send_r <= '1';
              byte_idx  <= 7;
            when 7 =>
              tx_data   <= sq_lat(7 downto 0);
              tx_send_r <= '1';
              byte_idx  <= 8;
            when 8 =>
              tx_data   <= "0000000" & vf_lat;
              tx_send_r <= '1';
              byte_idx  <= 9;
            when 9 =>
              -- Checksum = XOR of payload bytes 1..8
              chk := x_lat(23 downto 16)
                     xor x_lat(15 downto 8)
                     xor x_lat(7 downto 0)
                     xor sq_lat(31 downto 24)
                     xor sq_lat(23 downto 16)
                     xor sq_lat(15 downto 8)
                     xor sq_lat(7 downto 0)
                     xor ("0000000" & vf_lat);
              tx_data   <= chk;
              tx_send_r <= '1';
              byte_idx  <= 10;
            when 10 =>
              -- All bytes sent; wait here until UART finishes the last byte,
              -- then release so a new packet can be scheduled.
              sending <= '0';
            when others =>
              sending <= '0';
          end case;
        end if;

      end if;
    end if;
  end process;

end architecture;
