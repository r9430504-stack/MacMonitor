#import <Foundation/Foundation.h>

// Creates a virtual (extended) display of the given size and returns its
// display ID (0 on failure). macOS renders the desktop on it natively, so
// capturing it gives a crisp picture at that resolution — not an upscaled mirror.
//
// Создаёт виртуальный (расширенный) дисплей и возвращает его ID (0 при ошибке).
// macOS рисует на нём рабочий стол нативно — картинка резкая, а не растянутая.
uint32_t MMCreateVirtualDisplay(uint32_t width, uint32_t height, int hidpi);

// Removes the virtual display. · убирает виртуальный дисплей
void MMDestroyVirtualDisplay(void);
