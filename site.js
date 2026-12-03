const menuButton = document.querySelector('.menu-button');
const navigation = document.querySelector('.primary-nav');

menuButton?.addEventListener('click', () => {
  const isOpen = navigation.classList.toggle('is-open');
  menuButton.setAttribute('aria-expanded', String(isOpen));
  menuButton.firstChild.textContent = isOpen ? 'Close ' : 'Menu ';
});

navigation?.addEventListener('click', () => {
  if (!navigation.classList.contains('is-open')) return;

  navigation.classList.remove('is-open');
  menuButton.setAttribute('aria-expanded', 'false');
  menuButton.firstChild.textContent = 'Menu ';
});
