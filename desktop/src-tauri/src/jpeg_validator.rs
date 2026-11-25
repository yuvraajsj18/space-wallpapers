use crate::cache::CacheError;

struct Component {
    id: u8,
    h_factor: usize,
    v_factor: usize,
}

struct HuffmanTable {
    symbols: Vec<u8>,
    max_code: [i32; 17],
    val_offset: [isize; 17],
}

impl HuffmanTable {
    fn new(counts: &[u8; 16], symbols: Vec<u8>) -> Self {
        let mut max_code = [-1i32; 17];
        let mut val_offset = [0isize; 17];
        let mut code = 0i32;
        let mut offset = 0isize;
        for bits in 1..=16 {
            let count = counts[bits - 1] as i32;
            if count > 0 {
                val_offset[bits] = offset - code as isize;
                offset += count as isize;
                code += count;
                max_code[bits] = code - 1;
            }
            code <<= 1;
        }
        Self {
            symbols,
            max_code,
            val_offset,
        }
    }
}

struct BitReader<'a> {
    bytes: &'a [u8],
    offset: usize,
    bit_buffer: u32,
    bits_in_buffer: u8,
}

impl<'a> BitReader<'a> {
    fn new(bytes: &'a [u8], offset: usize) -> Self {
        Self {
            bytes,
            offset,
            bit_buffer: 0,
            bits_in_buffer: 0,
        }
    }

    fn next_byte(&mut self) -> Option<u8> {
        let b = *self.bytes.get(self.offset)?;
        self.offset += 1;
        if b == 0xFF {
            while self.offset < self.bytes.len() && self.bytes[self.offset] == 0xFF {
                self.offset += 1;
            }
            let next = *self.bytes.get(self.offset)?;
            if next == 0x00 {
                self.offset += 1;
                return Some(0xFF);
            } else {
                self.offset -= 1;
                return None;
            }
        }
        Some(b)
    }

    fn read_bit(&mut self) -> Option<i32> {
        if self.bits_in_buffer == 0 {
            let b = self.next_byte()?;
            self.bit_buffer = b as u32;
            self.bits_in_buffer = 8;
        }
        self.bits_in_buffer -= 1;
        Some(((self.bit_buffer >> self.bits_in_buffer) & 1) as i32)
    }

    fn skip_bits(&mut self, mut count: usize) -> bool {
        while count > 0 {
            if self.bits_in_buffer == 0 {
                let Some(b) = self.next_byte() else {
                    return false;
                };
                self.bit_buffer = b as u32;
                self.bits_in_buffer = 8;
            }
            let take = count.min(self.bits_in_buffer as usize);
            self.bits_in_buffer -= take as u8;
            count -= take;
        }
        true
    }

    fn decode_symbol(&mut self, table: &HuffmanTable) -> Option<u8> {
        let mut code = 0i32;
        for bits in 1..=16 {
            let bit = self.read_bit()?;
            code = (code << 1) | bit;
            if code <= table.max_code[bits] {
                let idx = code as isize + table.val_offset[bits];
                if idx < 0 || idx as usize >= table.symbols.len() {
                    return None;
                }
                return Some(table.symbols[idx as usize]);
            }
        }
        None
    }

    fn consume_restart_marker(&mut self, expected_index: usize) -> bool {
        self.bit_buffer = 0;
        self.bits_in_buffer = 0;
        while self.offset < self.bytes.len() && self.bytes[self.offset] == 0xFF {
            self.offset += 1;
        }
        let Some(&m) = self.bytes.get(self.offset) else {
            return false;
        };
        let expected = 0xD0u8 + (expected_index as u8 & 7);
        if m != expected {
            return false;
        }
        self.offset += 1;
        true
    }
}

pub fn validate_jpeg_bytes(bytes: &[u8]) -> Result<(), CacheError> {
    let err = |msg: &str| CacheError::InvalidImage(msg.to_string());
    if bytes.len() < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8 {
        return Err(err("missing JPEG SOI marker"));
    }

    let mut dc_tables: [Option<HuffmanTable>; 4] = [None, None, None, None];
    let mut ac_tables: [Option<HuffmanTable>; 4] = [None, None, None, None];
    let mut width = 0usize;
    let mut height = 0usize;
    let mut components: Vec<Component> = Vec::new();
    let mut is_baseline = false;
    let mut is_progressive = false;
    let mut restart_interval = 0usize;
    let mut saw_eoi = false;
    let mut saw_valid_scan = false;
    let mut progressive_full_spectral = false;

    let mut pos = 2usize;
    while pos < bytes.len() {
        if bytes[pos] != 0xFF {
            return Err(err("truncated JPEG marker stream"));
        }
        while pos < bytes.len() && bytes[pos] == 0xFF {
            pos += 1;
        }
        if pos >= bytes.len() {
            return Err(err("truncated JPEG marker"));
        }
        let marker = bytes[pos];
        pos += 1;

        if marker == 0xD9 {
            saw_eoi = true;
            break;
        }
        if marker == 0x01 || (0xD0..=0xD7).contains(&marker) {
            continue;
        }
        if pos + 2 > bytes.len() {
            return Err(err("truncated JPEG segment length"));
        }
        let seg_len = ((bytes[pos] as usize) << 8) | (bytes[pos + 1] as usize);
        if seg_len < 2 || pos + seg_len > bytes.len() {
            return Err(err("truncated JPEG segment body"));
        }
        let seg_start = pos + 2;
        let seg_end = pos + seg_len;

        match marker {
            0xC0 | 0xC1 | 0xC2 => {
                if seg_end - seg_start < 6 {
                    return Err(err("invalid SOF header"));
                }
                is_baseline = marker == 0xC0 || marker == 0xC1;
                is_progressive = marker == 0xC2;
                height = ((bytes[seg_start + 1] as usize) << 8) | (bytes[seg_start + 2] as usize);
                width = ((bytes[seg_start + 3] as usize) << 8) | (bytes[seg_start + 4] as usize);
                let comp_count = bytes[seg_start + 5] as usize;
                if comp_count == 0 || seg_start + 6 + comp_count * 3 > seg_end {
                    return Err(err("invalid SOF components"));
                }
                components.clear();
                for i in 0..comp_count {
                    let b = seg_start + 6 + i * 3;
                    let hv = bytes[b + 1];
                    let h = (hv >> 4) as usize;
                    let v = (hv & 0x0F) as usize;
                    if h == 0 || v == 0 {
                        return Err(err("invalid sampling factor"));
                    }
                    components.push(Component {
                        id: bytes[b],
                        h_factor: h,
                        v_factor: v,
                    });
                }
            }
            0xDD => {
                if seg_end - seg_start < 2 {
                    return Err(err("invalid DRI segment"));
                }
                restart_interval =
                    ((bytes[seg_start] as usize) << 8) | (bytes[seg_start + 1] as usize);
            }
            0xC4 => {
                let mut p = seg_start;
                while p < seg_end {
                    if p + 17 > seg_end {
                        return Err(err("truncated DHT table"));
                    }
                    let tc_th = bytes[p];
                    let class = (tc_th >> 4) as usize;
                    let id = (tc_th & 0x0F) as usize;
                    p += 1;
                    let mut counts = [0u8; 16];
                    counts.copy_from_slice(&bytes[p..p + 16]);
                    p += 16;
                    let total: usize = counts.iter().map(|&c| c as usize).sum();
                    if p + total > seg_end || id >= 4 {
                        return Err(err("invalid DHT symbols"));
                    }
                    let symbols = bytes[p..p + total].to_vec();
                    p += total;
                    let table = HuffmanTable::new(&counts, symbols);
                    if class == 0 {
                        dc_tables[id] = Some(table);
                    } else {
                        ac_tables[id] = Some(table);
                    }
                }
            }
            0xDA => {
                if seg_end - seg_start < 4 || width == 0 || height == 0 {
                    return Err(err("invalid SOS header"));
                }
                let scan_count = bytes[seg_start] as usize;
                if scan_count == 0 || seg_start + 1 + scan_count * 2 + 3 > seg_end {
                    return Err(err("invalid SOS components"));
                }
                let mut scan_comps = Vec::with_capacity(scan_count);
                for i in 0..scan_count {
                    let cid = bytes[seg_start + 1 + i * 2];
                    let td_ta = bytes[seg_start + 2 + i * 2];
                    let comp = components
                        .iter()
                        .find(|c| c.id == cid)
                        .ok_or_else(|| err("unknown SOS component"))?;
                    scan_comps.push((comp, (td_ta >> 4) as usize, (td_ta & 0x0F) as usize));
                }
                let spectral_end = bytes[seg_start + 2 + scan_count * 2];
                let approx_low = bytes[seg_start + 3 + scan_count * 2] & 0x0F;

                if is_baseline {
                    let max_h = components.iter().map(|c| c.h_factor).max().unwrap_or(1);
                    let max_v = components.iter().map(|c| c.v_factor).max().unwrap_or(1);
                    let total_mcus = if scan_count == 1 {
                        let c = scan_comps[0].0;
                        let cw = (width * c.h_factor).div_ceil(max_h);
                        let ch = (height * c.v_factor).div_ceil(max_v);
                        cw.div_ceil(8) * ch.div_ceil(8)
                    } else {
                        width.div_ceil(max_h * 8) * height.div_ceil(max_v * 8)
                    };

                    let mut reader = BitReader::new(bytes, seg_end);
                    let mut restart_counter = 0usize;

                    for mcu in 0..total_mcus {
                        if restart_interval > 0 && mcu > 0 && (mcu % restart_interval == 0) {
                            if !reader.consume_restart_marker(restart_counter) {
                                return Err(err("missing JPEG restart marker"));
                            }
                            restart_counter += 1;
                        }
                        for &(comp, dc_id, ac_id) in &scan_comps {
                            let dc_table = dc_tables
                                .get(dc_id)
                                .and_then(|t| t.as_ref())
                                .ok_or_else(|| err("missing DC Huffman table"))?;
                            let ac_table = ac_tables
                                .get(ac_id)
                                .and_then(|t| t.as_ref())
                                .ok_or_else(|| err("missing AC Huffman table"))?;
                            let blocks = if scan_count == 1 {
                                1
                            } else {
                                comp.h_factor * comp.v_factor
                            };
                            for _ in 0..blocks {
                                let dc_sym = reader
                                    .decode_symbol(dc_table)
                                    .ok_or_else(|| err("truncated JPEG DC scan"))?;
                                let dc_bits = (dc_sym & 0x0F) as usize;
                                if dc_bits > 0 && !reader.skip_bits(dc_bits) {
                                    return Err(err("truncated JPEG DC value"));
                                }
                                let mut coeff = 1usize;
                                while coeff < 64 {
                                    let ac_sym = reader
                                        .decode_symbol(ac_table)
                                        .ok_or_else(|| err("truncated JPEG AC scan"))?;
                                    if ac_sym == 0x00 {
                                        break;
                                    }
                                    let run = (ac_sym >> 4) as usize;
                                    let size = (ac_sym & 0x0F) as usize;
                                    if size == 0 {
                                        if run == 15 {
                                            coeff += 16;
                                            continue;
                                        }
                                        return Err(err("corrupt JPEG AC symbol"));
                                    }
                                    coeff += run + 1;
                                    if coeff > 64 || !reader.skip_bits(size) {
                                        return Err(err("truncated JPEG AC value"));
                                    }
                                }
                            }
                        }
                    }

                    saw_valid_scan = true;
                    pos = advance_to_next_marker(bytes, reader.offset);
                    continue;
                } else {
                    if is_progressive && spectral_end == 63 && approx_low == 0 {
                        progressive_full_spectral = true;
                    }
                    saw_valid_scan = true;
                    pos = advance_to_next_marker(bytes, seg_end);
                    continue;
                }
            }
            _ => {}
        }
        pos = seg_end;
    }

    if !saw_eoi || !saw_valid_scan {
        return Err(err("incomplete JPEG bitstream"));
    }
    if is_progressive && !progressive_full_spectral {
        return Err(err("incomplete progressive JPEG"));
    }
    Ok(())
}

fn advance_to_next_marker(bytes: &[u8], mut idx: usize) -> usize {
    while idx < bytes.len() {
        if bytes[idx] == 0xFF {
            let mut next = idx + 1;
            while next < bytes.len() && bytes[next] == 0xFF {
                next += 1;
            }
            if next >= bytes.len() {
                return bytes.len();
            }
            let b = bytes[next];
            if b == 0x00 || (0xD0..=0xD7).contains(&b) {
                idx = next + 1;
                continue;
            }
            return idx;
        }
        idx += 1;
    }
    bytes.len()
}
