# Novedades de Borges para KOReader

Cada sección es una versión publicada. El servidor lee de acá el texto que el
lector ve en «Ver novedades» antes de instalar, así que las notas viajan
dentro del paquete y quedan cubiertas por el mismo SHA-256 que el resto de la
release. Una versión sin sección se ofrece igual, sin novedades para mostrar.

Escribí en criollo y en presente, una línea por cambio, pensando en alguien
que está por tocar «Actualizar» en un lector de tinta electrónica.

## 2026.12.22.3

- Si cambiás la letra, los márgenes o las columnas y cerrás el libro enseguida, Borges ya no guarda un avance equivocado.

- If you change the font, margins or columns and close the book right away, Borges no longer saves the wrong progress.

## 2026.12.22.2

- Un señalador puesto en un lector ya no cierra KOReader en el otro. Si te pasaba con un libro, se arregla solo al abrirlo.
- El aviso para seguir donde quedaste en el otro lector sale junto con la página cuando despertás el lector en el inicio y abrís uno de tus dos últimos libros.
- Para eso, si tenés activado «Apagar el Wi-Fi al sincronizar», al despertar en el inicio el lector se conecta un momento, consulta y vuelve a apagar el Wi-Fi.
- Borges ya no queda sin conexión hasta reiniciar KOReader cuando el Wi-Fi tarda en estar listo.

- A bookmark added on one reader no longer closes KOReader on the other. If a book was affected, it fixes itself when you open it.
- The prompt to continue where you left off on the other reader now appears together with the page when you wake the reader on the home screen and open one of your two most recent books.
- To do that, if “Turn Wi-Fi off after syncing” is on, waking the reader on the home screen connects briefly, checks and turns Wi-Fi off again.
- Borges no longer stays offline until you restart KOReader when Wi-Fi is slow to become ready.

## 2026.12.22.1

- Borges trabaja menos al leer, guardar, dormir y cerrar un libro. Se usa igual que antes.
- El archivo donde espera lo que llega para libros que todavía no abriste ocupa menos de la mitad, y se lee y se escribe más rápido.

- Borges does less work while you read, save, put the reader to sleep or close a book. Everything works as before.
- The file that holds incoming changes for books you haven't opened yet takes up less than half the space, and is faster to read and write.

## 2026.12.21.1

- Ya podés descargar libros sin autor desde la biblioteca de Borges sin que se cierre KOReader.

- You can now download books with no author listed from your Borges library without KOReader closing.

## 2026.12.15.3

- Si tenés Funes, sus fichas nuevas bajan solas con la misma conexión que usa Borges: al abrir un libro, al despertar el lector y al dormirlo. No prende el Wi-Fi de más: espera a que terminen los dos y lo apaga.

- If you use Funes, its new descriptions now download over the same connection Borges uses: when you open a book, wake the reader or put it to sleep. Wi-Fi is not turned on any extra times; it goes off once both are done.

## 2026.12.15.2

- Biblioteca queda para descargar libros y elegir la carpeta. Para instalar Home o Funes, entrá en Plugins y actualizaciones.
- En Lectura y subrayados podés retomar un libro, consultar cuánto te falta y ajustar los subrayados. En Ayuda hay una guía rápida sin conexión.
- Revisá lo pendiente en Sincronización y Wi-Fi. Si activaste la opción de ahorro, Borges espera a que terminen los envíos y las consultas de posición antes de apagar el Wi-Fi que encendió.
- Menos escrituras durante la lectura y al entrar en reposo. Si no hay espacio para recibir más cambios, se conservan los pendientes.
- Si se interrumpe la instalación, al recuperar la copia se vuelve a abrir la versión correcta.

- Library now contains book downloads and the download folder. Find Home and Funes in Plugins and updates.
- Use Reading and highlights to resume a book, check time left or adjust highlights. Help includes an offline quick guide.
- Check unsent changes in Sync and Wi-Fi. With power saving enabled, Borges waits for transfers and reading position prompts before turning off Wi-Fi it switched on.
- Borges writes less during reading and at sleep. It keeps pending changes if the inbox fills up.
- After an interrupted installation, Borges reopens the restored version on the first start.

## 2026.12.08.1

- New: Borges > Library > Install Borges Home. Borges Home is a home screen for KOReader with the book you are reading, today's pages and minutes, your reading diary and the battery. It is its own plugin and works offline, from the book files and KOReader's reading statistics. Borges downloads it from your server, checks every file and asks you to restart KOReader.
- When you mark a book as finished, on hold or reading in KOReader, Borges now gets it: a finished book counts as finished even if you stopped a few pages before the end, and rereading it keeps the date you first finished it.
- Battery by state: Borges now tells apart what the battery spends while you read, while the reader sits idle and while it sleeps, with the light and Wi-Fi of each moment. Borges Home shows it in its Battery tab.
- Pages at your measure: Borges counts the pages you read in your usual font size and layout, so making the letters bigger no longer inflates the count.
- The home screen that came inside Borges moved to Borges Home.

## 2026.12.02.1

- New: Borges > Library > Install Funes. Funes shows who is who in the book you are reading, only up to where you have read: characters, places, terms and what happened before, without spoilers. Borges downloads it from your server, checks every file before installing it and asks you to restart KOReader. The entry only shows while Funes is not installed; after that, Funes updates itself.

## 2026.12.01.1

- Highlight handles: while you drag a handle, the highlight now grows and shrinks with your finger in its own color, like when you select text. Before, a gray highlight looked blank until you let go.

## 2026.11.30.2

- New, off by default: Borges > Advanced > Adjust highlights by dragging their ends. A highlight you are making or editing shows a handle at its start and another at its end. Drag one to move that end word by word, also to another line; drag it into the bottom right corner to keep going on the next page, or the top left corner to go back. Works in EPUB and PDF.
- With that option on, the highlight menu moves out of the way so it never covers the text you are adjusting. The style and color of your highlights stay exactly as KOReader draws them, and KOReader's own adjust buttons keep working.

## 2026.11.30.1

- When you open a book or wake the reader, the "Continue where you left off on another device" prompt now shows up on its own as soon as Wi-Fi works. Before, if the network took a second longer to answer right after Wi-Fi came on, the check failed quietly and the prompt only appeared after tapping the menu.

## 2026.11.17.1

- New: Borges > Library > Time per chapter. It shows how long each chapter of the open book took you, from KOReader's own reading statistics, and next to it the time KOReader estimated when you started that chapter (the same "⤻" figure of the status bar). Tap a chapter to see the details. It works without Wi-Fi.
- The web shows the same list in "How you read this book", for your whole reading history. For that, the reader sends the table of contents of the book once, when it changes. Only chapter titles and pages, never the text.

## 2026.11.15.1

- Putting the reader to sleep is faster. It sends your position and reading time first, in one short step, and anything left over goes out later in the background instead of holding the screen.
- Borges now measures your reading in words. Your reading diary on the web shows your real reading speed, how much time is left in each book and where you slowed down. Only counts and positions are sent, never the text of the book.
- The status bar can show how much time is left in the book, based on how fast you actually read it. Turn on "External content" in the status bar settings to see it.
- Reading time on the web no longer counts a reader left open on the table. Borges notes how each page was reached, when you last touched the screen and how the reader went to sleep.
- Your other readers and the web can open the same paragraph where you stopped, even with another font or another file of the same book. Borges keeps the first words of that screen for this, and overwrites them every time you move.
- Two books that KOReader identifies with the same code no longer mix their highlights or their positions.
- Renaming a book file no longer sends all of its old highlights again.
- Each new capture has its own switch in Advanced, on by default.

## 2026.11.14.1

- Turning Wi-Fi off by hand while reading no longer leaves the reader unresponsive. A status message meant for the sleep screen was being drawn over the book, and it swallowed every touch until the reader was put to sleep and woken up again.

## 2026.11.12.2

- Your page now always reaches your other readers. Before sending anything, the reader checks where you last read and sends its own page if that was here. It also does this for books you already closed, with Wi-Fi turned on by hand, and after a connection that failed when waking up.
- If another reader went further in the meantime, nothing is overwritten: the next time you open that book on this reader, it asks you which page to keep.

## 2026.11.12.1

- With "Wi-Fi only to sync" on, the page you reached is sent again before the reader sleeps. If the connection on waking up failed, highlights and reading time were uploaded but the position was not, so another reader opened the book much further back.

## 2026.11.11.5

- A reader whose syncing had stopped for good after an earlier version saved one change twice now starts syncing again on its own. The stuck change is sent as a new one, and nothing already saved in your account is touched.

## 2026.11.11.4

- A highlight made on the web or on another reader now appears on the page you are looking at. It was being saved in the book but stayed invisible until you closed the book and opened it again.

## 2026.11.11.3

- Highlighting uses far less battery. Saving new highlights used to rewrite the whole synchronization file once per highlight; now a group of highlights is one small save.
- KOReader starts and opens books faster when other readers have left many highlights pending.
- Changing the font size no longer sends every highlight of the book again, and two readers no longer keep sending each other the same highlight.
- Putting the reader to sleep sends your position, statistics and highlights together in one step, and waking it with nothing new makes two requests instead of four.
- Reading without Wi-Fi no longer wakes the reader between pages to save your position; it is saved when KOReader saves, when you close the book and when the reader goes to sleep.
- Connecting to sync no longer shows KOReader's own "Scanning for networks" and "Connected to network" notices on top of the page.
- New option in Advanced, for Kobo: Turn Wi-Fi off after syncing. Borges connects in the background with no notice over the page, turns Wi-Fi off as soon as syncing is done so the reader can rest between pages, and turns it on for a moment when you put it to sleep to upload your reading. If it cannot connect when you start reading, it tells you once. Off by default.
- A note you wrote on a highlight is kept when the same highlight arrives from another reader, and highlights waiting for a book you have not opened are no longer dropped when there are more than 500.
- Nothing is lost in the change: the previous synchronization file is kept next to the new ones.

## 2026.11.09.1

- Download books from my library now opens a list you can tap, with the most recently added books first. Tap a book to see its size and download it.
- The list has pages, and Load more books brings the rest when the library is large.

## 2026.11.05.1

- A position saved from another edition of the book, or from another reader, no longer leaves you where you were and overwrites your place. If it does not exist in this copy, the book opens at the same percentage instead.

## 2026.09.21.1

- The Library, Status and help, and Advanced menus no longer close KOReader on Android. If one entry cannot be read, it shows a plain label and stays off instead of taking the whole app down.
- When that happens, a notice shows what failed so it can be sent through Report a problem.
- The separators inside those menus are drawn as lines again, not as empty rows.

## 2026.09.20.5

- Use the Borges installation folder and English package guide.
- Keep setup instructions applicable to every reader running KOReader.

## 2026.09.20.4

- The installation folder is now borges.koplugin. Close KOReader and rename the existing plugin folder before copying this package over it. Keep your configuration files and only one installed copy.
- The plugin appears as Borges and preserves existing account settings and offline synchronization data.

## 2026.09.20.3

- Borges tiene dirección nueva: borges.runadev.com. Si tu lector ya estaba
  configurado, no tenés que cambiar nada: la dirección anterior sigue
  respondiendo para los lectores que la tienen guardada.
- Un lector recién instalado apunta solo a la dirección nueva.

## 2026.09.20.2

- El aviso de actualización vuelve a aparecer al abrir el menú de Borges cuando hay una versión pendiente.
- El aviso espera si se cierra el menú durante la consulta y solo se marca como mostrado después de abrirse correctamente.

## 2026.09.20.1

- Borges habla el idioma de tu KOReader. Con KOReader en castellano todo sigue igual; en cualquier otro idioma el plugin aparece entero en inglés, menús, avisos y mensajes de error incluidos.
- Los avisos que antes salían siempre en inglés (inicio de sesión, Dropbox, actualizador) ahora también están en castellano.
- Si cambiás el idioma de KOReader, el plugin cambia con él sin reiniciar.

## 2026.09.18.14

- La pregunta para retomar la lectura aparece también con «Sincronizar sola» apagado. Ese ajuste ya no impide consultar la última posición al abrir, despertar o reconectar el lector.
- Tu progreso sigue pendiente hasta consultar y elegir; ninguna posición se cambia sin tu confirmación.

## 2026.09.18.13

- Al abrir o retomar un libro, preguntamos dónde seguir si la última lectura fue en otro dispositivo, aunque esté más atrás o en la misma posición. Si fue en este lector, no preguntamos.
- Consultamos antes de enviar el progreso, también en «Sincronizar ahora». Cerrar, suspender, reiniciar o perder la conexión conservan lo pendiente sin tapar la lectura del otro aparato.
- Tanto «Ir a esa posición» como «Seguir aquí» guardan tu elección antes de enviarla. Si se corta la conexión, no perdemos esa decisión.
- Una actualización de pantalla en el mismo lugar del libro ya no se registra como una nueva lectura.

## 2026.09.18.12

- Si la posición guardada en otro lector está más adelante en el libro, vuelve a aparecer la pregunta para ir ahí aunque una marca local tenga una hora posterior.
- Comprobamos la ubicación dentro del libro y respetamos «Seguir aquí». Nunca cambiamos de página sin tu confirmación.

## 2026.09.18.11

- Al abrir o retomar un libro, conservamos la referencia de lectura anterior mientras conecta el Wi-Fi y responde Borges. Una actualización de página durante esa espera ya no oculta el aviso de otro lector.
- Seguimos pidiendo confirmación antes de cambiar de posición y descartando las lecturas que ya eran anteriores al retomar el libro.

## 2026.09.18.10

- En Kobo y Kindle, Borges conecta directamente al abrir o retomar un libro, evitando la espera de la restauración automática de KOReader.
- Al iniciar esta versión con una cuenta configurada, desactivamos esa restauración una sola vez. Podés volver a activarla en los ajustes de red de KOReader si lo preferís.
- Conservamos tus opciones de preguntar antes de conectar o seguir sin conexión, y la posibilidad de cancelar.

## 2026.09.18.9

- La sincronización hace menos trabajo al guardar sus pendientes, especialmente en lectores más lentos.
- Si nada cambió, evitamos volver a escribir la cola; el respaldo se conserva sin copiarlo entero cada vez.
- Conservamos la recuperación de datos y protegemos el guardado si se interrumpe la escritura.

## 2026.09.18.8

- Corregimos el guardado de la sincronización para conservar los eventos pendientes al reiniciar KOReader.
- Recuperamos los archivos afectados por valores nulos y guardamos copias de los originales antes de repararlos.
- Si un archivo tiene otro daño que no podemos recuperar, avisamos del error sin reemplazar la cola por una vacía.

## 2026.09.18.7

- Si falla la conexión automática al despertar, intentamos conectar una vez con las redes guardadas en KOReader, después de que termine el intento anterior.
- Se mantienen la conexión inmediata cuando ya hay Wi-Fi y la opción de cancelar y seguir leyendo.
- Respetamos las preferencias de activar, preguntar o seguir sin conexión; si la recuperación falla, nos detenemos.

## 2026.09.18.6

- Al abrir o retomar un libro, te preguntamos por la lectura más reciente de otro dispositivo, aunque esté más atrás.
- Si elegís seguir acá, recordamos tu decisión para esa actualización; una lectura posterior puede volver a avisarte.
- Buscamos primero el progreso del libro abierto, sin esperar a descargar todo el historial.
- Reconectar o reenviar una posición conserva la hora en que leíste, incluso después de leer sin Wi-Fi.
- Mantenemos las mejoras de conexión Wi-Fi y la lectura disponible mientras se sincroniza.

## 2026.09.18.5

- Buscamos tu progreso sin el cartel que tapaba la lectura e impedía pasar páginas.
- Al retomar con Wi-Fi conectado, la búsqueda empieza sin la espera adicional de un segundo.
- Mientras se conecta el Wi-Fi, podés cancelar, apagarlo y seguir leyendo sin sincronizar. El aviso se cierra al conectar.
- Buscar una actualización vuelve a mostrar una respuesta cuando falla la conexión, en vez de cerrar el cartel en silencio.

## 2026.09.18.4

- La sincronización recupera los pendientes que quedaban atascados con un error de secuencia, sin borrar ni duplicar lo guardado.
- «Sincronizar ahora» vuelve a intentar todos los pendientes, incluso después de varios fallos.
- Cada etapa de la sincronización muestra tres puntos animados mientras trabaja; las solicitudes de red se ejecutan en segundo plano.

## 2026.09.18.3

- Corregimos el cierre de KOReader al aparecer «Buscando tu progreso…» al abrir o retomar un libro.
- Se mantienen la sincronización en segundo plano y la prioridad del progreso del libro abierto.

## 2026.09.18.2

- Al abrir o retomar un libro, buscamos primero su progreso más reciente en otro lector, aunque haya mucho historial pendiente.
- Podés seguir pasando páginas mientras se sincroniza. Si la consulta tarda, aparece «Buscando tu progreso… Podés seguir leyendo».
- Elegir una posición y cerrar un libro guardan los cambios al instante y dejan los envíos en segundo plano.
- El aviso de progreso descarta los toques acumulados antes de aparecer, para evitar elecciones accidentales.
- Los subrayados y el historial siguen sincronizándose sin adelantar ni perder cambios pendientes.

## 2026.09.18.1

- La sincronización automática usa la red en segundo plano para que puedas seguir usando KOReader al arrancar.
- Si un envío pendiente falla, queda guardado para el próximo intento sin repetirlo continuamente.
- «Vincular con un código» funciona con varias cuentas: generás el código en el lector y lo ingresás desde tu cuenta de Borges en el celular o la computadora.
- El código sirve una sola vez y vence a los 5 minutos. Al terminar, el lector muestra a qué cuenta quedó conectado.

## 2026.09.17.4

- Al elegir «Ir a esa posición», vas al lugar que mostraba el cartel aunque
  lleguen más actualizaciones mientras decidís. Ya no se cancela tu elección
  con «Mientras decidías llegó una posición más nueva».
- Los avances recibidos también preguntan antes de mover el libro.
- Las posiciones de lectura web aparecen como «la web».

## 2026.09.17.3

- Los fallos repetidos de sincronización y descarga pueden informarse automáticamente para que podamos corregirlos.
- Los reportes no incluyen libros, subrayados, notas ni contraseñas. Podés desactivarlos en Estado y ayuda.
- El envío se hace en segundo plano y espera a que haya Wi-Fi; no enciende la conexión.

## 2026.09.17.2

- El servidor permite retomar la sincronización cuando el lector conserva una
  marca anterior, sin bloquearse con «Committed cursor cannot move backwards».
- Los cambios pendientes se recuperan página por página. Esta corrección del
  servidor también beneficia a las versiones anteriores del plugin.

## 2026.09.17.1

- Entrás con tu usuario y contraseña de Borges desde el lector. Ya no hace
  falta copiar una clave larga a mano.
- El menú se llama Borges y tiene una sola acción para sincronizar: antes
  había que acordarse de cuál tocar.
- Al reconectar, el lector pregunta una sola vez si querés seguir donde
  quedaste en otro aparato. Si le decís que no, no vuelve a insistir.
- Si algo falla, «Reportar un problema» te da el código de soporte de este
  lector para que podamos mirarlo.

## 2026.07.24.1

- El lector avisa cuando hay una versión nueva al reconectar el Wi-Fi o al
  abrir el menú, sin encender la radio por su cuenta.
- El aviso aparece una sola vez por versión y nunca encima de la lectura.
- «Actualización disponible» queda en el menú Borges hasta que la instales.
- La instalación sigue siendo tuya: se descarga, se verifica y recién
  entonces se ofrece reiniciar.
