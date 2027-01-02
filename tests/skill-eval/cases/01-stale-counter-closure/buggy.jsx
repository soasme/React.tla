import { useState } from 'react';

export function Counter({ saveCount }) {
  const [count, setCount] = useState(0);

  async function handleClick() {
    await saveCount(count);
    setCount(count + 1);
  }

  return <button onClick={handleClick}>{count}</button>;
}
