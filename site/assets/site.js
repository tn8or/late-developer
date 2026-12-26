const hero = document.getElementById('darkroom');
const door = document.getElementById('door');
const quip = document.getElementById('quip');
door.hidden = false;
door.addEventListener('click', () => {
  const lit = hero.classList.toggle('lit');
  door.textContent = lit ? door.dataset.shut : door.dataset.open;
  door.setAttribute('aria-pressed', String(lit));
  quip.textContent = lit ? quip.dataset.open : '';
});

const compare = document.getElementById('compare');
const range = compare.querySelector('input');
const move = () => compare.style.setProperty('--pos', `${range.value}%`);
range.addEventListener('input', move);
move();
