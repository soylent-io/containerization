/*
 * Copyright © 2026 Apple Inc. and the Containerization project authors.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *   https://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#ifndef __CZ_LOOP_H
#define __CZ_LOOP_H

#include <stddef.h>

/*
 * Attach `path` to a free loop device with autoclear set, and write the
 * device path into `out_dev`. The device detaches when its last user goes
 * away, so keep the returned fd open until the device is mounted, then close it.
 *
 * Returns the open loop device fd on success, -errno on failure.
 *
 * Linux-only; on other targets the symbol is not provided.
 */
int cz_loop_attach(const char *path, int readonly, char *out_dev, size_t out_dev_len);

#endif /* __CZ_LOOP_H */
