import { useImperativeHandle, useRef, useState } from 'react';

function Child({ ref, onSubmit }) {
  const [text, setText] = useState(1);

  useImperativeHandle(ref, () => ({
    submit: () => onSubmit(text),
  }), [text]);

  return <button onClick={() => setText(2)}>edit</button>;
}

export function Parent({ onSubmit }) {
  const childRef = useRef(null);

  return (
    <div>
      <Child ref={childRef} onSubmit={onSubmit} />
      <button onClick={() => childRef.current?.submit()}>submit</button>
    </div>
  );
}
