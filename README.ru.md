<p align="center"><img src="docs/icon.png" width="128" alt="Винтик с улыбкой"></p>

<h1 align="center">Wintik</h1>

<p align="center"><b>Windows-игры на твоём Mac. Бесплатно.</b><br>
Бесплатная альтернатива CrossOver с открытым кодом для Mac на чипах Apple.</p>

<p align="center">
<a href="https://github.com/WintikApp/wintik/releases/latest/download/Wintik.dmg"><img src="docs/button-download-ru.png" height="44" alt="Скачать для Mac"></a>
<a href="https://wintik.app/ru/"><img src="docs/button-site.png" height="44" alt="Сайт: wintik.app"></a>
<a href="https://ko-fi.com/wintik"><img src="docs/button-beer-ru.png" height="44" alt="Угости меня пивом"></a>
</p>

<p align="center"><a href="README.md">English</a> · <b>Русский</b></p>

![Библиотека Wintik: Heroes of Might & Magic III с кнопкой «Играть», ниже обложки Grand Theft Auto IV, Need for Speed, Counter-Strike и других игр](docs/library-ru.webp)

## Как начать играть

1. Скачай `.dmg`, открой его и перетащи Wintik в «Программы».
2. Открой Wintik и нажми **«Установить Steam»**. Всё нужное скачается само.
3. Войди в Steam и скачай игру. Она появится в Wintik: нажми **«Играть»**.

Ещё можно бросить на окно установщик, файл `.exe`, архив `.zip` или целую папку.

**Нужен** Mac на чипе Apple (M1 или новее) и macOS 15 или новее. Windows не нужна.

## Что работает

Идут не все игры. Эти, если не указано иное, запускал и проверял человек на Mac с чипом M1 и 16 ГБ памяти:

| Игра | Как идёт |
| --- | --- |
| Call of Duty: Modern Warfare 3 (2011), кампания | Работает. Мультиплеер не проверяли |
| Command & Conquer Generals Zero Hour | Работает: так ответил игрок с M2 Pro и 16 ГБ. Сами мы её не запускали |
| Command & Conquer Remastered Collection | Отлично |
| Contraband Police | Отлично |
| Cossacks 3 | Работает, с ускорением |
| Counter-Strike 1.6 | Отлично |
| Grand Theft Auto IV: The Complete Edition | Запускается, но на нашем Mac с M1 и 16 ГБ подтормаживает. На более мощных не проверяли. Сначала откроется лаунчер Rockstar |
| Heroes of Might & Magic III: HD Edition | Отлично |
| Куинджи, 93 (93, Kuindzhi) | Работает со звуком, на нашем Mac с M1 на низких настройках графики |
| Left 4 Dead 2 | Отлично |
| MECCHA CHAMELEON | Отлично, по сети тоже |
| Need for Speed: Most Wanted (2012) | Отлично, с ускорением. Нужен аккаунт EA |
| Serious Sam 3: BFE | Отлично, с ускорением |
| Spore | Отлично |
| Age of Empires II: Definitive Edition | Отлично, со своим ускорением. Играй только офлайн: в онлайне есть риск потерять аккаунт. В Steam есть и версия для Mac |
| Sleeping Dogs (2012) | Не запускается из-за защиты от копирования Steam |

Часто не работают онлайн-игры с античитом. Пока не поддерживаются Epic Games, GOG Galaxy и Battle.net.
DirectX 12 экспериментальный и требует бесплатный файл от Apple: в настройках написано, какой.

Твоей игры нет в списке? Попробуй. Когда выйдешь из игры, Wintik спросит, заработала ли она, и ответ поможет другим.

## Полезно знать

- **Ускорение.** Старые 32-битные игры на чипах Apple бывают медленными. Для проверенных игр Wintik включает
  ускорение сам, для остальных есть кнопка рядом с «Играть».
- **Микрофон** для игр выключен, пока не включишь его в настройках.
- **Обновления** ставятся сами, но никогда во время игры.
- **Удаление.** «Удалить всё» в настройках стирает приложение, игры и все созданные файлы. Если просто перетащить
  Wintik в корзину, он предложит сделать то же самое.

## Что Wintik отправляет

Без аккаунта, рекламы и слежки. Wintik отправляет данные, только когда нажмёшь кнопку:

- ответ на вопрос «Игра заработала?»: игру, да или нет, версии Wintik и macOS, модель Mac и объём памяти;
- журнал игры, если решишь приложить его к сообщению о проблеме. Сначала он показывается тебе, имена, папки и
  аккаунты из него убраны.

Для работы Wintik обращается к GitHub (движок и обновления) и к Steam (установщик и обложки игр).

## Что-то сломалось?

Нажми в приложении **«Сообщить о проблеме»**: откроется короткая форма, аккаунт не нужен. Или создай
[issue](https://github.com/WintikApp/wintik/issues).

## Угости меня пивом

Wintik бесплатный и таким останется. Если благодаря ему у тебя снова пошла любимая старая игра,
[угости меня пивом](https://ko-fi.com/wintik). Кофе тоже подойдёт.

## Сборка, благодарности и лицензия

Как собрать Wintik самому и кому спасибо, написано в [английском README](README.md#build-it-yourself). Лицензия:
[GPL-3.0](LICENSE), у сторонних частей свои лицензии, они перечислены в [THIRD-PARTY.md](THIRD-PARTY.md).

Wintik не связан с CodeWeavers, Microsoft, Valve и Apple. CrossOver это торговая марка CodeWeavers, Windows:
Microsoft, Steam: Valve, Mac: Apple.
