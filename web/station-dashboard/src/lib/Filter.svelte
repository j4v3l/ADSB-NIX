<script lang="ts">
  import { Search } from '@lucide/svelte';
  let {
    query = $bindable(),
    label,
    placeholder,
  }: { query: string; label: string; placeholder?: string } = $props();
</script>

<label class="filter">
  <Search size={16} />
  <input type="search" aria-label={label} placeholder={placeholder ?? label} bind:value={query} />
</label>
