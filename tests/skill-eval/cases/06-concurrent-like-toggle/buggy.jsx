import { useState } from 'react';

export function LikeButton({ apiSetLiked }) {
  const [liked, setLiked] = useState(false);

  async function handleClick() {
    const next = !liked;
    setLiked(next);
    await apiSetLiked(next);
  }

  return (
    <button onClick={handleClick}>
      {liked ? 'liked' : 'unliked'}
    </button>
  );
}
