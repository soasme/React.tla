import { useState } from 'react';

export function LikeButton({ apiSetLiked }) {
  const [liked, setLiked] = useState(false);
  const [pending, setPending] = useState(false);

  async function handleClick() {
    if (pending) return;
    const next = !liked;
    setLiked(next);
    setPending(true);
    try {
      await apiSetLiked(next);
    } finally {
      setPending(false);
    }
  }

  return (
    <button disabled={pending} onClick={handleClick}>
      {liked ? 'liked' : 'unliked'}
    </button>
  );
}
