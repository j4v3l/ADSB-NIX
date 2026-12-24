<script lang="ts">
  import { onMount } from 'svelte';
  import { Snowflake } from '@lucide/svelte';

  let { effect, done }: { effect: 'flyby' | 'snow'; done: () => void } = $props();
  onMount(() => {
    const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const timer = setTimeout(done, reduced ? 1250 : effect === 'snow' ? 4000 : 2700);
    return () => clearTimeout(timer);
  });
</script>

<div class="sky" aria-hidden="true">
  {#if effect === 'flyby'}
    <div class="glider">
      <svg width="36" height="27" viewBox="0 0 36 27" fill="none">
        <path d="m1 2 34 10-32 13 7-11z" fill="#e85422" />
        <path d="m1 2 9 12 25-2z" fill="#ff9c6b" />
        <path d="m10 14-7 11 13-9 19-4z" fill="#aa411a" />
        <path d="M3 25 35 12l-19 4z" fill="#fb7237" />
      </svg>
    </div>
  {:else}
    {#each Array(18) as _, i}
      <span style:left={2 + i * 5.5 + '%'} style:animation-delay={((i * 37) % 17) / 10 + 's'}>
        <Snowflake size={10 + (i % 5) * 3} />
      </span>
    {/each}
  {/if}
</div>

<style>
  .sky {
    position: fixed;
    z-index: 8;
    inset: 0 0 auto;
    height: var(--bar);
    overflow: hidden;
    pointer-events: none;
    user-select: none;
  }
  .glider,
  .sky span {
    position: absolute;
    top: 5px;
    color: var(--primary);
  }
  .glider {
    left: var(--nav);
    transform: rotate(-12deg);
  }
  .sky span {
    opacity: 0;
  }
  .sky span:nth-child(4n) {
    opacity: 0.65;
  }
  @media (prefers-reduced-motion: no-preference) {
    .glider {
      left: 0;
      animation: fly 2.6s linear both;
    }
    .glider::before {
      content: '';
      position: absolute;
      top: 13px;
      right: 100%;
      width: 140px;
      border-top: 1px dashed var(--accent);
      mask-image: linear-gradient(to right, transparent, #000);
    }
    .sky span {
      animation: drift 2.15s ease-in-out both;
    }
  }
  @keyframes fly {
    0% {
      transform: translate(-50px, 13px) rotate(-4deg);
    }
    30% {
      transform: translate(30vw, 0);
    }
    60% {
      transform: translate(60vw, 21px) rotate(6deg);
    }
    77% {
      transform: translate(77vw, 17px) rotate(-4deg);
    }
    100% {
      transform: translate(calc(100vw + 150px), -24px) rotate(-9deg);
    }
  }
  @keyframes drift {
    0% {
      transform: translate(-8px, -30px);
      opacity: 0;
    }
    35%,
    65% {
      opacity: 0.8;
    }
    100% {
      transform: translate(20px, 60px) rotate(115deg);
      opacity: 0;
    }
  }
</style>
