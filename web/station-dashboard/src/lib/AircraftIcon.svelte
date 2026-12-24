<script lang="ts" module>
  // Original top views share a centre and a north-facing nose.
  const paths = {
    light:
      'M0-11Q1.6-11 1.6-8L2-4 10-3 11-2V.5H2L1 7 5 8.5V10H1L0 11-1 10H-5V8.5L-1 7-2 .5H-11V-2L-10-3-2-4-1.6-8Q-1.6-11 0-11Z',
    turboprop:
      'M0-11Q1.8-10 1.8-7V-4H4V-6H6V-4L11-3V0H6V1H4V0H1.8L1 7 5 9V10.5L0 10-5 10.5V9L-1 7-1.8 0H-4V1H-6V0H-11V-3L-6-4V-6H-4V-4H-1.8V-7Q-1.8-10 0-11Z',
    small:
      'M0-11Q1.5-10 1.5-7L1.6-3 10 1V3L1.5 1 1.2 4 3 4V7H1L4 9V10.5L0 9.6-4 10.5V9L-1 7H-3V4H-1.2L-1.5 1-10 3V1L-1.6-3-1.5-7Q-1.5-10 0-11Z',
    jet: 'M0-11Q1.8-10 1.8-6L1.9-2 10 3V5L1.8 3 1 8 4 10V11L0 10-4 11V10L-1 8-1.8 3-10 5V3L-1.9-2-1.8-6Q-1.8-10 0-11Z',
    heavy:
      'M0-11.5Q2-10 2-7L2-3 4-1.8V-3H6V-.6L11 3V5.5L2 3 1.2 7.6 5 10V11.5L0 10.4-5 11.5V10L-1.2 7.6-2 3-11 5.5V3L-6-.6V-3H-4V-1.8L-2-3V-7Q-2-10 0-11.5Z',
    fighter: 'M0-11 2-3 4-5 4-2 10 5 10 7 3 5 5 10 0 9-5 10-3 5-10 7-10 5-4-2-4-5-2-3Z',
    rotor:
      'M0-9Q4-8 3-3L8-9 10-7 4-1 10 5 8 7 3 2 1 4 1 8 4 9 4 10 1 10 0 11-1 10-4 10-4 9-1 8-1 4-3 2-8 7-10 5-4-1-10-7-8-9-3-3Q-4-8 0-9Z',
    glider: 'M0-9 1.5-3 11-2 11 0 1 0 .6 8 4 9 4 10-4 10-4 9-.6 8-1 0-11 0-11-2-1.5-3Z',
    balloon: 'M-8-3A8 8 0 0 1 8-3Q8 1 3 6H-3Q-8 1-8-3M-2.5 8H2.5V11H-2.5Z',
    parachute: 'M-11 0A11 10 0 0 1 11 0Q5-3 0 0Q-5-3-11 0M-10 .5-7 0 0 7 7 0 10 .5 2 8V11H-2V8Z',
    drone:
      'M-8-5A3.5 3.5 0 1 1-5-8L0-2 5-8A3.5 3.5 0 1 1 8-5L2 0 8 5A3.5 3.5 0 1 1 5 8L0 2-5 8A3.5 3.5 0 1 1-8 5L-2 0Z',
    tower: 'M-9-8H9L7-1H3V8H6V10H-6V8H-3V-1H-7ZM-6-6-5-3H5L6-6Z',
    vehicle: 'M-5-10H5L7-5V9H-7V-5ZM-4-5V-2H4V-5Z',
    obstacle: 'M0-11 11 9H-11ZM0-5-6 6H6Z',
  };
</script>

<script lang="ts">
  import type { aircraftSymbol } from './aircraft';
  let { symbol }: { symbol: ReturnType<typeof aircraftSymbol> } = $props();
</script>

<svg
  class="aircraft-icon"
  viewBox="-12 -12 24 24"
  aria-hidden="true"
  data-shape={symbol.shape}
  data-direction={symbol.hollow ? 'unknown' : symbol.angle}
  style:--size={symbol.scale}
>
  <path
    d={paths[symbol.shape]}
    fill-rule="evenodd"
    transform={symbol.angle == null ? undefined : 'rotate(' + symbol.angle + ')'}
    fill={symbol.hollow ? 'var(--icon-surface, none)' : 'currentColor'}
    stroke={symbol.hollow ? 'currentColor' : 'var(--icon-surface, none)'}
    stroke-width={symbol.hollow ? 1.15 : 1.65}
    paint-order={symbol.hollow ? 'fill stroke' : 'stroke fill'}
    vector-effect="non-scaling-stroke"
    stroke-linejoin="round"
  />
</svg>

<style>
  svg {
    width: calc(var(--icon-size, 16px) * var(--size));
    height: calc(var(--icon-size, 16px) * var(--size));
    overflow: visible;
    pointer-events: none;
  }
</style>
