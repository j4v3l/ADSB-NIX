<script lang="ts">
  let {
    load,
    label,
    loading = false,
    failure = '',
  }: {
    load: () => void;
    label: string;
    loading?: boolean;
    failure?: string;
  } = $props();

  function observe(node: HTMLElement) {
    if (!('IntersectionObserver' in window)) return;
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting && !failure && !loading) load();
      },
      { root: node.closest('.modal-body, .flight-scroll'), rootMargin: '0px 0px 120px 0px' },
    );
    observer.observe(node);
    return () => observer.disconnect();
  }
</script>

<div {@attach observe}>
  {#if failure}<span role="alert">{failure}</span>{/if}
  <button type="button" class="link" disabled={loading} onclick={load}>
    {loading ? 'Loading…' : failure ? 'Try again' : label}
  </button>
</div>

<style>
  div {
    display: flex;
    align-items: center;
    justify-content: center;
    flex-wrap: wrap;
    gap: 10px;
    padding-block: 12px;
  }
  button {
    min-height: 34px;
  }
  span {
    color: var(--amber);
    font-size: 12px;
  }
</style>
