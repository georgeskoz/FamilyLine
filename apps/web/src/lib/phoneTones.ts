/** Repeats a two-note phone tone until the returned function is called. */
function repeatTone(
  everySeconds: number,
  bursts: [start: number, length: number][],
  volume: number
) {
  let ctx: AudioContext | null = null;
  const ring = () => {
    try {
      ctx = ctx ?? new AudioContext();
      void ctx.resume();
      const gain = ctx.createGain();
      gain.gain.value = volume;
      gain.connect(ctx.destination);
      for (const [start, length] of bursts) {
        for (const frequency of [440, 480]) {
          const osc = ctx.createOscillator();
          osc.frequency.value = frequency;
          osc.connect(gain);
          osc.start(ctx.currentTime + start);
          osc.stop(ctx.currentTime + start + length);
        }
      }
    } catch {
      // Browsers block sound until the person has clicked on the page.
    }
  };
  ring();
  const interval = window.setInterval(ring, everySeconds * 1000);
  return () => {
    window.clearInterval(interval);
    void ctx?.close();
  };
}

/** What you hear when someone calls you. */
export const playRingtone = () =>
  repeatTone(
    4,
    [
      [0, 0.9],
      [1.2, 0.9],
    ],
    0.25
  );

/** What you hear while the other person's phone rings. */
export const playRingback = () => repeatTone(6, [[0, 2]], 0.06);
