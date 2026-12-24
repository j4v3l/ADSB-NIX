export function enableKeyboardScrolling(node: HTMLElement) {
  // Add a keyboard scroll target only while the content overflows.
  const observer = new ResizeObserver(() => {
    if (node.scrollHeight > node.clientHeight) node.tabIndex = 0;
    else node.removeAttribute('tabindex');
  });
  observer.observe(node);
  observer.observe(node.firstElementChild!);
  return () => observer.disconnect();
}
