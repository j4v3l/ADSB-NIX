<script lang="ts" generics="Value extends string">
  import { Check, ChevronDown } from '@lucide/svelte';
  import { tick } from 'svelte';

  type Option = {
    value: Value;
    label?: string;
    detail?: string;
    disabled?: boolean;
    danger?: boolean;
  };
  let {
    id,
    label,
    value,
    options,
    onchange,
    disabled = false,
    initial = false,
    compact = false,
  }: {
    id?: string;
    label: string;
    value: Value;
    options: Option[];
    onchange: (value: Value) => void;
    disabled?: boolean;
    initial?: boolean;
    compact?: boolean;
  } = $props();

  const listId = $props.id();
  let trigger: HTMLButtonElement;
  let open = $state(false);
  let cursor = $state<Value>();
  let query = '';
  let lastKey = 0;
  const enabled = $derived(options.filter((o) => !o.disabled));
  const selected = $derived(enabled.find((o) => o.value === value));
  const active = $derived(enabled.find((o) => o.value === cursor) ?? selected ?? enabled[0]);
  const optionId = (o: Option) => listId + '-' + options.indexOf(o);

  function close() {
    open = false;
    query = '';
    cursor = undefined;
  }
  function show() {
    trigger.focus({ preventScroll: true });
    open = true;
  }
  function choose(item: Option) {
    if (item.disabled || disabled) return;
    close();
    trigger.focus({ preventScroll: true });
    if (item.value !== value) onchange(item.value);
  }
  async function move(item: Option) {
    cursor = item.value;
    await tick();
    document.getElementById(optionId(item))?.scrollIntoView({ block: 'nearest' });
  }
  function keydown(event: KeyboardEvent) {
    const key = event.key;
    if (key === 'Tab') return close();
    if (key === 'Escape' && open) {
      event.preventDefault();
      return close();
    }
    if (event.ctrlKey || event.metaKey || event.altKey || event.isComposing) return;
    if (key === 'Enter' || key === ' ') {
      event.preventDefault();
      if (!event.repeat) open ? choose(active) : show();
    } else if (['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(key)) {
      event.preventDefault();
      const index = enabled.indexOf(active);
      const next =
        key === 'Home'
          ? 0
          : key === 'End'
            ? enabled.length - 1
            : index + (key === 'ArrowDown' ? 1 : -1);
      if (open || key === 'Home' || key === 'End') {
        move(enabled[Math.max(0, Math.min(next, enabled.length - 1))]);
      }
      show();
    } else if (key.length === 1) {
      event.preventDefault();
      const now = performance.now();
      query = (now - lastKey < 700 ? query : '') + key.toLowerCase();
      lastKey = now;
      const match = enabled.find((o) =>
        [o.label, o.value].some((text) => text?.toLowerCase().startsWith(query)),
      );
      if (match) {
        show();
        move(match);
      }
    }
  }

  // Fixed positioning keeps the list clear of scrolling forms and dialog footers.
  function place(list: HTMLElement) {
    function position() {
      const rect = trigger.getBoundingClientRect();
      const edge = 8;
      const gap = 5;
      const width = Math.min(
        Math.max(rect.width, 162),
        document.documentElement.clientWidth - 2 * edge,
      );
      const above = rect.top - gap - edge;
      const below = window.innerHeight - rect.bottom - gap - edge;
      const upwards = below < Math.min(list.scrollHeight + 2, 306) && above > below;
      list.style.width = width + 'px';
      list.style.left =
        Math.max(edge, Math.min(rect.left, document.documentElement.clientWidth - width - edge)) +
        'px';
      list.style.maxHeight = Math.min(306, Math.max(above, below)) + 'px';
      list.style.top = upwards ? 'auto' : rect.bottom + gap + 'px';
      list.style.bottom = upwards ? window.innerHeight - rect.top + gap + 'px' : 'auto';
    }
    function outside(event: PointerEvent) {
      if (!event.composedPath().includes(trigger) && !event.composedPath().includes(list)) close();
    }
    position();
    list.querySelector('[aria-selected="true"]')?.scrollIntoView({ block: 'nearest' });
    const observer = new ResizeObserver(position);
    observer.observe(trigger);
    window.addEventListener('resize', position);
    document.addEventListener('scroll', position, true);
    document.addEventListener('pointerdown', outside, true);
    return () => {
      observer.disconnect();
      window.removeEventListener('resize', position);
      document.removeEventListener('scroll', position, true);
      document.removeEventListener('pointerdown', outside, true);
    };
  }
</script>

<button
  bind:this={trigger}
  type="button"
  role="combobox"
  class={{ dropdown: true, compact, danger: selected?.danger }}
  {id}
  {value}
  disabled={disabled || !enabled.length}
  data-initial={initial || undefined}
  aria-label={label}
  aria-expanded={open}
  aria-haspopup="listbox"
  aria-controls={open ? listId : undefined}
  aria-activedescendant={open && active ? optionId(active) : undefined}
  onclick={() => (open ? close() : show())}
  onkeydown={keydown}
  onblur={close}
>
  <span>{selected?.label ?? value}</span>
  <ChevronDown size={compact ? 14 : 16} />
</button>
{#if open}
  <div class="options" id={listId} role="listbox" aria-label={label} {@attach place}>
    {#each options as item, i}
      <button
        type="button"
        role="option"
        id={listId + '-' + i}
        tabindex="-1"
        aria-selected={item === selected}
        class={{ highlighted: item === active, danger: item.danger }}
        disabled={item.disabled}
        onmousedown={(event) => event.preventDefault()}
        onpointermove={() => {
          if (!item.disabled) cursor = item.value;
        }}
        onclick={() => choose(item)}
      >
        <span>
          {item.label ?? item.value}{#if item.detail}<small>{item.detail}</small>{/if}
        </span>
        {#if item === selected}<Check size={16} strokeWidth={2.3} />{/if}
      </button>
    {/each}
  </div>
{/if}

<style>
  .dropdown,
  .options button {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    text-align: left;
    font-weight: 450;
    color: var(--ink);
  }
  .dropdown span {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .dropdown :global(svg) {
    color: var(--muted);
  }
  .dropdown:enabled:hover {
    border-color: var(--muted);
  }
  .dropdown[aria-expanded='true'] {
    border-color: var(--primary);
    box-shadow: 0 0 0 2px color-mix(in srgb, var(--primary) 13%, transparent);
  }
  .dropdown[aria-expanded='true'] :global(svg) {
    color: var(--primary);
    transform: rotate(180deg);
  }
  @media (prefers-reduced-motion: no-preference) {
    .dropdown :global(svg) {
      transition: transform 140ms ease;
    }
    .options {
      animation: reveal 130ms ease-out;
    }
  }
  @keyframes reveal {
    from {
      opacity: 0;
    }
  }
  .dropdown.compact {
    background: transparent;
    color: var(--muted);
    padding: 0;
    font-size: 12px;
    width: auto;
    border: none;
    min-height: 26px;
    box-shadow: none;
  }
  .dropdown.compact:hover {
    color: var(--ink);
  }
  .options {
    position: fixed;
    z-index: 10;
    overflow-y: auto;
    overscroll-behavior: contain;
    scrollbar-width: thin;
    scrollbar-color: var(--muted) transparent;
    border: 1px solid var(--border);
    border-radius: 6px;
    box-shadow:
      0 8px 24px light-dark(#101e1821, #0007),
      0 1px 3px #09181010;
    padding: 4px;
    background: var(--panel);
    font:
      14px/1.4 Inter,
      sans-serif;
  }
  .options button {
    width: 100%;
    padding: 8px 10px;
    min-height: 37px;
    border-radius: 3px;
    overflow-wrap: anywhere;
  }
  .options small {
    font:
      12px/1.5 Plex,
      monospace;
    margin-top: 2px;
  }
  .options button[aria-selected='true'] {
    font-weight: 600;
    color: var(--primary);
    background: color-mix(in srgb, var(--primary) 9%, var(--panel));
  }
  .options button.highlighted {
    background: var(--faint);
  }
  .options button.highlighted[aria-selected='true'] {
    background: color-mix(in srgb, var(--primary) 15%, var(--panel));
  }
  .options button.danger,
  .dropdown.danger {
    color: var(--amber);
  }
  @media (pointer: coarse) {
    .options button,
    .dropdown:not(.compact) {
      min-height: 44px;
    }
  }
</style>
