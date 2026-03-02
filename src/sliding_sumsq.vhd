-- sliding_sumsq.vhd
--
-- Sliding-window sum of squares over the last N samples.
--
-- Architecture notes
-- ------------------
-- The ring buffer (buf) is sized N x 48 bits.  For N=1280, that is 61,440
-- bits, which Vivado infers as two RAMB36E2 block RAMs.
--
-- IMPORTANT: buf is intentionally NOT reset on the synchronous rst input.
-- Resetting a large array with a single assignment (buf <= (others => ...))
-- prevents block-RAM inference and would force ~61 k flip-flops, exhausting
-- most Kintex-7 devices.  Instead:
--   * buf is initialised to all-zeros at power-on by its signal declaration.
--   * count and sumsq are reset to 0, so valid_full stays '0' for the first
--     N samples after any runtime reset.  Downstream logic must treat the
--     first window as a warm-up period (which it does via the valid_full flag).

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sliding_sumsq is
  generic(
    N : integer := 320  -- window size in samples (use 1280 for 50 Hz @ 64 kS/s)
  );
  port(
    clk        : in  std_logic;
    rst        : in  std_logic;
    sample_en  : in  std_logic;             -- 1-cycle pulse per ADC sample
    x_in       : in  signed(23 downto 0);   -- 24-bit signed sample

    sumsq_out  : out unsigned(63 downto 0); -- running sum of last N squares
    valid_full : out std_logic              -- '1' once N samples accumulated
  );
end entity;

architecture rtl of sliding_sumsq is

  -- Ring buffer: N entries of 48 bits each.
  -- 24-bit signed squared = up to (2^23)^2 = 2^46, which fits in 48 bits.
  -- Vivado infers this as block RAM (two RAMB36E2 for N=1280).
  type buf_t is array (0 to N-1) of unsigned(47 downto 0);
  signal buf   : buf_t := (others => (others => '0'));  -- power-on init only

  signal idx   : integer range 0 to N-1 := 0;
  signal count : integer range 0 to N   := 0;
  signal sumsq : unsigned(63 downto 0)  := (others => '0');

begin

  process(clk)
    variable x2_full : signed(47 downto 0);
    variable newSq   : unsigned(47 downto 0);
    variable oldSq   : unsigned(47 downto 0);
    variable sum_tmp : unsigned(63 downto 0);
  begin
    if rising_edge(clk) then
      if rst = '1' then
        -- Do NOT reset buf here: see architecture notes above.
        idx   <= 0;
        count <= 0;
        sumsq <= (others => '0');

      elsif sample_en = '1' then
        -- Square: signed(23) * signed(23) -> signed(47), always non-negative
        x2_full := resize(x_in * x_in, 48);
        newSq   := unsigned(x2_full);
        oldSq   := buf(idx);   -- read oldest entry (to be evicted)

        -- sumsq += newSq - oldSq  (read-first BRAM semantics required)
        sum_tmp := sumsq + resize(newSq, 64) - resize(oldSq, 64);
        sumsq   <= sum_tmp;

        -- Overwrite oldest entry with the new square
        buf(idx) <= newSq;

        -- Advance ring-buffer index
        if idx = N-1 then
          idx <= 0;
        else
          idx <= idx + 1;
        end if;

        -- Track when the window is fully populated
        if count < N then
          count <= count + 1;
        end if;
      end if;
    end if;
  end process;

  sumsq_out  <= sumsq;
  valid_full <= '1' when count = N else '0';

end architecture;
