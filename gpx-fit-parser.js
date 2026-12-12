// ==================== UTILIDADES GEOGRÁFICAS Y PARSEO/EXPORTACIÓN GPX & FIT ====================

function haversineDistance(lat1, lon1, lat2, lon2) {
    const R = 6371;
    const dLat = (lat2 - lat1) * Math.PI / 180;
    const dLon = (lon2 - lon1) * Math.PI / 180;
    const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
              Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) *
              Math.sin(dLon / 2) * Math.sin(dLon / 2);
    return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function calculateMaxGrade(coords, altitudes) {
    if (!coords || coords.length < 2 || !altitudes || altitudes.length < 2) return 8.5;
    let maxGrade = 0;
    const step = Math.max(1, Math.floor(coords.length / 50));

    for (let i = step; i < coords.length; i += step) {
        const distKm = haversineDistance(coords[i - step].lat, coords[i - step].lng, coords[i].lat, coords[i].lng);
        const distM = distKm * 1000;
        const altDiffM = (altitudes[i] || 0) - (altitudes[i - step] || 0);

        if (distM > 5 && altDiffM > 0) {
            const grade = (altDiffM / distM) * 100;
            if (grade > maxGrade && grade < 35) {
                maxGrade = grade;
            }
        }
    }
    return maxGrade > 0 ? parseFloat(maxGrade.toFixed(1)) : 8.5;
}

function decodePolylineSafe(encoded) {
    if (!encoded || typeof encoded !== 'string') return [];
    const clean = encoded.trim().replace(/\\/g, '\\\\');
    if (!clean) return [];

    if (window.google && google.maps && google.maps.geometry && google.maps.geometry.encoding) {
        try {
            const decoded = google.maps.geometry.encoding.decodePath(clean);
            if (Array.isArray(decoded) && decoded.length > 0) {
                return decoded.map(p => ({ lat: p.lat(), lng: p.lng() }));
            }
        } catch (e) {}
    }

    const points = [];
    let index = 0, lat = 0, lng = 0;
    while (index < clean.length) {
        let b, shift = 0, result = 0;
        do {
            if (index >= clean.length) return points;
            b = clean.charCodeAt(index++) - 63;
            result |= (b & 0x1f) << shift;
            shift += 5;
        } while (b >= 0x20);
        lat += ((result & 1) ? ~(result >> 1) : (result >> 1));

        shift = 0;
        result = 0;
        do {
            if (index >= clean.length) return points;
            b = clean.charCodeAt(index++) - 63;
            result |= (b & 0x1f) << shift;
            shift += 5;
        } while (b >= 0x20);
        lng += ((result & 1) ? ~(result >> 1) : (result >> 1));

        points.push({ lat: lat / 1e5, lng: lng / 1e5 });
    }
    return points;
}

function parseGPX(gpxXmlText) {
    const parser = new DOMParser();
    const xmlDoc = parser.parseFromString(gpxXmlText, "text/xml");
    const trkpts = xmlDoc.querySelectorAll("trkpt");
    const gpxNameNode = xmlDoc.querySelector("trk > name") || xmlDoc.querySelector("metadata > name");
    const routeName = gpxNameNode && gpxNameNode.textContent ? gpxNameNode.textContent.trim() : '';

    const coords = [];
    const altitudes = [];
    const timestamps = [];
    let totalDistKm = 0;
    let totalElevGain = 0;
    let movingSeconds = 0;
    let maxSpeedKmh = 0;
    let lastAlt = null;

    trkpts.forEach((pt, index) => {
        const lat = parseFloat(pt.getAttribute("lat"));
        const lng = parseFloat(pt.getAttribute("lon"));
        const eleNode = pt.querySelector("ele");
        const timeNode = pt.querySelector("time");
        const ele = eleNode ? parseFloat(eleNode.textContent) : 0;
        const ts = timeNode && timeNode.textContent ? Date.parse(timeNode.textContent) : NaN;

        if (!isNaN(lat) && !isNaN(lng)) {
            coords.push({ lat, lng });
            altitudes.push(ele);
            timestamps.push(!isNaN(ts) ? ts : null);

            if (index > 0) {
                const prevPt = coords[index - 1];
                const segDistKm = haversineDistance(prevPt.lat, prevPt.lng, lat, lng);
                totalDistKm += segDistKm;

                if (lastAlt !== null && ele > lastAlt) {
                    totalElevGain += (ele - lastAlt);
                }

                const prevTs = timestamps[index - 1];
                const currTs = timestamps[index];
                if (prevTs && currTs && currTs > prevTs) {
                    const dtSec = (currTs - prevTs) / 1000;
                    const segSpeedKmh = (segDistKm / (dtSec / 3600));
                    if (segSpeedKmh > 0.5 && segSpeedKmh < 120) {
                        movingSeconds += dtSec;
                        if (segSpeedKmh > maxSpeedKmh) {
                            maxSpeedKmh = segSpeedKmh;
                        }
                    }
                }
            }
            lastAlt = ele;
        }
    });

    const validTimes = timestamps.filter(t => t !== null);
    const totalSeconds = validTimes.length >= 2
        ? Math.max(0, Math.round((validTimes[validTimes.length - 1] - validTimes[0]) / 1000))
        : 0;
    const effectiveMovingSecs = movingSeconds > 0 ? Math.round(movingSeconds) : totalSeconds;
    const avgSpeedKmh = effectiveMovingSecs > 0 && totalDistKm > 0
        ? parseFloat((totalDistKm / (effectiveMovingSecs / 3600)).toFixed(1))
        : 0;

    let accMeters = 0;
    const trackpoints = coords.map((c, idx) => {
        if (idx > 0) {
            accMeters += haversineDistance(coords[idx - 1].lat, coords[idx - 1].lng, c.lat, c.lng) * 1000;
        }
        return {
            seq: idx,
            latitude: c.lat,
            longitude: c.lng,
            elevation: Number.isFinite(altitudes[idx]) ? altitudes[idx] : null,
            recorded_at: timestamps[idx] ? new Date(timestamps[idx]).toISOString() : null,
            distance_from_start: Number(accMeters.toFixed(2))
        };
    });

    return {
        coords,
        altitudes,
        trackpoints,
        routeName,
        distance: parseFloat(totalDistKm.toFixed(2)),
        elevation: Math.round(totalElevGain),
        movingSeconds: effectiveMovingSecs || 5400,
        totalSeconds: totalSeconds || effectiveMovingSecs || 6300,
        avgSpeed: avgSpeedKmh || 20.0,
        maxSpeed: maxSpeedKmh > 0 ? parseFloat(maxSpeedKmh.toFixed(1)) : 38.0,
        maxGrade: calculateMaxGrade(coords, altitudes),
        startTime: validTimes.length > 0 ? new Date(validTimes[0]).toISOString() : new Date().toISOString()
    };
}

function parseFIT(arrayBuffer) {
    const view = new DataView(arrayBuffer);
    if (view.byteLength < 12) {
        throw new Error('Archivo FIT demasiado corto');
    }

    const headerSize = view.getUint8(0);
    const dataSize = view.getUint32(4, true);
    const sig = String.fromCharCode(
        view.getUint8(8),
        view.getUint8(9),
        view.getUint8(10),
        view.getUint8(11)
    );
    if (sig !== '.FIT') {
        throw new Error('Cabecera .FIT no válida');
    }

    const FIT_EPOCH_MS = Date.UTC(1989, 11, 31, 0, 0, 0);
    const SEMICIRCLES_TO_DEG = 180 / Math.pow(2, 31);

    const baseTypes = {
        0x00: { kind: 'enum', size: 1, invalid: 0xFF },
        0x01: { kind: 'sint8', size: 1, invalid: 0x7F },
        0x02: { kind: 'uint8', size: 1, invalid: 0xFF },
        0x83: { kind: 'sint16', size: 2, invalid: 0x7FFF },
        0x84: { kind: 'uint16', size: 2, invalid: 0xFFFF },
        0x85: { kind: 'sint32', size: 4, invalid: 0x7FFFFFFF },
        0x86: { kind: 'uint32', size: 4, invalid: 0xFFFFFFFF },
        0x07: { kind: 'string', size: 1, invalid: 0x00 },
        0x88: { kind: 'float32', size: 4, invalid: null },
        0x89: { kind: 'float64', size: 8, invalid: null },
        0x0A: { kind: 'uint8z', size: 1, invalid: 0x00 },
        0x8B: { kind: 'uint16z', size: 2, invalid: 0x0000 },
        0x8C: { kind: 'uint32z', size: 4, invalid: 0x00000000 },
        0x0D: { kind: 'byte', size: 1, invalid: 0xFF },
        0x8E: { kind: 'sint64', size: 8, invalid: null },
        0x8F: { kind: 'uint64', size: 8, invalid: null },
        0x90: { kind: 'uint64z', size: 8, invalid: null }
    };

    function readFieldValue(dv, offset, size, baseType, littleEndian) {
        const bt = baseTypes[baseType] || { kind: 'uint8', size: 1, invalid: 0xFF };
        if (bt.kind === 'string') {
            let out = '';
            for (let i = 0; i < size; i++) {
                const c = dv.getUint8(offset + i);
                if (c === 0) break;
                out += String.fromCharCode(c);
            }
            return out.trim();
        }
        if (bt.kind === 'uint8' || bt.kind === 'enum' || bt.kind === 'uint8z' || bt.kind === 'byte') {
            if (size === 1) {
                const v = dv.getUint8(offset);
                return v === bt.invalid ? null : v;
            }
            const arr = [];
            for (let i = 0; i < size; i++) arr.push(dv.getUint8(offset + i));
            return arr;
        }
        if (bt.kind === 'sint8') {
            const v = dv.getInt8(offset);
            return v === bt.invalid ? null : v;
        }
        if (bt.kind === 'uint16' || bt.kind === 'uint16z') {
            if (size >= 2) {
                const v = dv.getUint16(offset, littleEndian);
                return v === bt.invalid ? null : v;
            }
            return dv.getUint8(offset);
        }
        if (bt.kind === 'sint16') {
            if (size >= 2) {
                const v = dv.getInt16(offset, littleEndian);
                return v === bt.invalid ? null : v;
            }
            return dv.getInt8(offset);
        }
        if (bt.kind === 'uint32' || bt.kind === 'uint32z') {
            if (size >= 4) {
                const v = dv.getUint32(offset, littleEndian);
                return v === bt.invalid ? null : v;
            }
            return dv.getUint8(offset);
        }
        if (bt.kind === 'sint32') {
            if (size >= 4) {
                const v = dv.getInt32(offset, littleEndian);
                return v === bt.invalid ? null : v;
            }
            return dv.getInt8(offset);
        }
        if (bt.kind === 'float32' && size >= 4) {
            const v = dv.getFloat32(offset, littleEndian);
            return Number.isFinite(v) ? v : null;
        }
        if (bt.kind === 'float64' && size >= 8) {
            const v = dv.getFloat64(offset, littleEndian);
            return Number.isFinite(v) ? v : null;
        }
        return null;
    }

    const endOffset = Math.min(view.byteLength, headerSize + dataSize);
    let offset = headerSize;
    const definitions = {};
    let lastTimestampSec = null;

    const coords = [];
    const altitudes = [];
    const timestamps = [];
    let sessionSummary = null;

    let calcDistKm = 0;
    let calcElevGain = 0;
    let calcMovingSec = 0;
    let calcMaxSpeedKmh = 0;
    let lastAlt = null;

    let firstTemp = null;
    let minTemp = null;
    let maxTemp = null;
    let sumTemp = 0;
    let countTemp = 0;

    let hrSum = 0;
    let hrCount = 0;
    let hrMaxCalc = null;
    let recCalSum = 0;

    while (offset < endOffset) {
        const hdr = view.getUint8(offset);
        offset += 1;

        let isDefinition = false;
        let hasDevFields = false;
        let localType = 0;

        if ((hdr & 0x80) !== 0) {
            localType = (hdr >> 5) & 0x03;
            const timeOffset = hdr & 0x1F;
            if (lastTimestampSec !== null) {
                lastTimestampSec += ((timeOffset - (lastTimestampSec & 0x1F)) & 0x1F);
            }
        } else {
            isDefinition = (hdr & 0x40) !== 0;
            hasDevFields = (hdr & 0x20) !== 0;
            localType = hdr & 0x0F;
        }

        if (isDefinition) {
            if (offset + 5 > endOffset) break;
            offset += 1;
            const arch = view.getUint8(offset);
            offset += 1;
            const littleEndian = arch === 0;
            const globalMsgNum = view.getUint16(offset, littleEndian);
            offset += 2;
            const numFields = view.getUint8(offset);
            offset += 1;

            const fields = [];
            for (let i = 0; i < numFields; i++) {
                if (offset + 3 > endOffset) break;
                const fieldDefNum = view.getUint8(offset);
                const size = view.getUint8(offset + 1);
                const baseType = view.getUint8(offset + 2);
                offset += 3;
                fields.push({ fieldDefNum, size, baseType });
            }

            let devTotalSize = 0;
            if (hasDevFields) {
                if (offset + 1 > endOffset) break;
                const numDevFields = view.getUint8(offset);
                offset += 1;
                for (let d = 0; d < numDevFields; d++) {
                    if (offset + 3 > endOffset) break;
                    const devSize = view.getUint8(offset + 1);
                    offset += 3;
                    devTotalSize += devSize;
                }
            }

            definitions[localType] = {
                littleEndian,
                globalMsgNum,
                fields,
                devTotalSize
            };
        } else {
            const def = definitions[localType];
            if (!def) break;

            const recordValues = {};
            let cursor = offset;
            for (const f of def.fields) {
                if (cursor + f.size > endOffset) {
                    cursor = endOffset;
                    break;
                }
                recordValues[f.fieldDefNum] = readFieldValue(view, cursor, f.size, f.baseType, def.littleEndian);
                cursor += f.size;
            }
            offset = Math.min(endOffset, cursor + (def.devTotalSize || 0));

            if (def.globalMsgNum === 20) {
                let tsSec = recordValues[253];
                if (typeof tsSec === 'number' && tsSec > 0) {
                    lastTimestampSec = tsSec;
                } else if (lastTimestampSec !== null) {
                    tsSec = lastTimestampSec;
                }

                const rawLat = recordValues[0];
                const rawLng = recordValues[1];
                const rawAlt = recordValues[78] !== undefined && recordValues[78] !== null ? recordValues[78] : recordValues[2];
                const rawSpeed = recordValues[73] !== undefined && recordValues[73] !== null ? recordValues[73] : recordValues[6];
                const rawHr = recordValues[3];
                const rawTemp = recordValues[13];
                const rawRecCal = recordValues[33];

                if (typeof rawHr === 'number' && Number.isFinite(rawHr) && rawHr > 0 && rawHr < 250) {
                    const hrInt = Math.round(rawHr);
                    hrSum += hrInt;
                    hrCount += 1;
                    if (hrMaxCalc === null || hrInt > hrMaxCalc) hrMaxCalc = hrInt;
                }

                if (typeof rawRecCal === 'number' && Number.isFinite(rawRecCal) && rawRecCal >= 0) {
                    recCalSum += rawRecCal;
                }

                if (typeof rawTemp === 'number' && Number.isFinite(rawTemp) && rawTemp >= -40 && rawTemp <= 80) {
                    if (firstTemp === null) firstTemp = rawTemp;
                    if (minTemp === null || rawTemp < minTemp) minTemp = rawTemp;
                    if (maxTemp === null || rawTemp > maxTemp) maxTemp = rawTemp;
                    sumTemp += rawTemp;
                    countTemp += 1;
                }

                const lat = typeof rawLat === 'number' ? rawLat * SEMICIRCLES_TO_DEG : NaN;
                const lng = typeof rawLng === 'number' ? rawLng * SEMICIRCLES_TO_DEG : NaN;
                const ele = typeof rawAlt === 'number' ? (rawAlt / 5) - 500 : (lastAlt !== null ? lastAlt : 0);
                const tsMs = typeof tsSec === 'number' ? FIT_EPOCH_MS + tsSec * 1000 : NaN;

                if (!isNaN(lat) && !isNaN(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180) {
                    const prevPt = coords.length > 0 ? coords[coords.length - 1] : null;
                    const prevTs = timestamps.length > 0 ? timestamps[timestamps.length - 1] : null;

                    coords.push({ lat, lng });
                    altitudes.push(Number(ele.toFixed(1)));
                    timestamps.push(!isNaN(tsMs) ? tsMs : null);

                    if (prevPt) {
                        const segDistKm = haversineDistance(prevPt.lat, prevPt.lng, lat, lng);
                        calcDistKm += segDistKm;

                        if (lastAlt !== null && ele > lastAlt) {
                            calcElevGain += (ele - lastAlt);
                        }

                        let segSpeedKmh = 0;
                        if (typeof rawSpeed === 'number' && rawSpeed > 0) {
                            segSpeedKmh = (rawSpeed / 1000) * 3.6;
                        } else if (prevTs && !isNaN(tsMs) && tsMs > prevTs) {
                            const dtSec = (tsMs - prevTs) / 1000;
                            if (dtSec > 0) segSpeedKmh = segDistKm / (dtSec / 3600);
                        }

                        if (segSpeedKmh > 0.5 && segSpeedKmh < 120) {
                            if (prevTs && !isNaN(tsMs) && tsMs > prevTs) {
                                calcMovingSec += (tsMs - prevTs) / 1000;
                            }
                            if (segSpeedKmh > calcMaxSpeedKmh) {
                                calcMaxSpeedKmh = segSpeedKmh;
                            }
                        }
                    }
                    lastAlt = ele;
                }
            } else if (def.globalMsgNum === 18) {
                const startTs = typeof recordValues[2] === 'number' ? FIT_EPOCH_MS + recordValues[2] * 1000 : null;
                const elapsedSec = typeof recordValues[7] === 'number' ? recordValues[7] / 1000 : null;
                const timerSec = typeof recordValues[8] === 'number' ? recordValues[8] / 1000 : null;
                const distM = typeof recordValues[9] === 'number' ? recordValues[9] / 100 : null;
                const caloriesVal = typeof recordValues[11] === 'number' && recordValues[11] >= 0 ? Math.round(recordValues[11]) : null;
                const avgSpdRaw = recordValues[124] !== undefined && recordValues[124] !== null ? recordValues[124] : recordValues[14];
                const maxSpdRaw = recordValues[125] !== undefined && recordValues[125] !== null ? recordValues[125] : recordValues[15];
                const ascentM = typeof recordValues[22] === 'number' ? recordValues[22] : null;
                const avgHr = typeof recordValues[16] === 'number' && recordValues[16] > 0
                    ? Math.round(recordValues[16])
                    : (typeof recordValues[15] === 'number' && recordValues[15] > 0 && recordValues[15] < 240 ? Math.round(recordValues[15]) : null);
                const maxHr = typeof recordValues[17] === 'number' && recordValues[17] > 0
                    ? Math.round(recordValues[17])
                    : (typeof recordValues[16] === 'number' && recordValues[16] > 0 && avgHr !== null && recordValues[16] >= avgHr ? Math.round(recordValues[16]) : null);

                const sessAvgTemp = [recordValues[24], recordValues[96], recordValues[13]]
                    .find((v) => typeof v === 'number' && Number.isFinite(v) && v >= -40 && v <= 80) ?? null;

                sessionSummary = {
                    startTime: startTs ? new Date(startTs).toISOString() : null,
                    distanceKm: typeof distM === 'number' && distM > 0 ? parseFloat((distM / 1000).toFixed(2)) : null,
                    movingSeconds: typeof timerSec === 'number' && timerSec > 0 ? Math.round(timerSec) : null,
                    totalSeconds: typeof elapsedSec === 'number' && elapsedSec > 0 ? Math.round(elapsedSec) : null,
                    elevationM: typeof ascentM === 'number' && ascentM >= 0 ? Math.round(ascentM) : null,
                    avgSpeedKmh: typeof avgSpdRaw === 'number' && avgSpdRaw > 0 ? parseFloat(((avgSpdRaw / 1000) * 3.6).toFixed(1)) : null,
                    maxSpeedKmh: typeof maxSpdRaw === 'number' && maxSpdRaw > 0 ? parseFloat(((maxSpdRaw / 1000) * 3.6).toFixed(1)) : null,
                    totalCalories: caloriesVal,
                    avgHeartRate: avgHr,
                    maxHeartRate: maxHr,
                    avgTemperature: sessAvgTemp
                };
            }
        }
    }

    const validTimes = timestamps.filter(t => t !== null);
    const fallbackTotalSec = validTimes.length >= 2
        ? Math.max(0, Math.round((validTimes[validTimes.length - 1] - validTimes[0]) / 1000))
        : 0;
    const movingSeconds = sessionSummary?.movingSeconds || (Math.round(calcMovingSec) || fallbackTotalSec || 5400);
    const totalSeconds = sessionSummary?.totalSeconds || (fallbackTotalSec || movingSeconds || 6300);
    const distance = sessionSummary?.distanceKm || parseFloat(calcDistKm.toFixed(2));
    const elevation = sessionSummary?.elevationM !== null && sessionSummary?.elevationM !== undefined
        ? sessionSummary.elevationM
        : Math.round(calcElevGain);
    const avgSpeed = sessionSummary?.avgSpeedKmh || (movingSeconds > 0 && distance > 0
        ? parseFloat((distance / (movingSeconds / 3600)).toFixed(1))
        : 20.0);
    const maxSpeed = sessionSummary?.maxSpeedKmh || (calcMaxSpeedKmh > 0
        ? parseFloat(calcMaxSpeedKmh.toFixed(1))
        : 38.0);
    const startTime = sessionSummary?.startTime || (validTimes.length > 0
        ? new Date(validTimes[0]).toISOString()
        : new Date().toISOString());

    let accMetersFit = 0;
    const trackpoints = coords.map((c, idx) => {
        if (idx > 0) {
            accMetersFit += haversineDistance(coords[idx - 1].lat, coords[idx - 1].lng, c.lat, c.lng) * 1000;
        }
        return {
            seq: idx,
            latitude: c.lat,
            longitude: c.lng,
            elevation: Number.isFinite(altitudes[idx]) ? altitudes[idx] : null,
            recorded_at: timestamps[idx] ? new Date(timestamps[idx]).toISOString() : null,
            distance_from_start: Number(accMetersFit.toFixed(2))
        };
    });

    const resolvedFirstTemp = firstTemp ?? sessionSummary?.avgTemperature ?? null;
    const startTempNum = typeof resolvedFirstTemp === 'number' ? Number(resolvedFirstTemp.toFixed(1)) : null;
    const avgTempNum = countTemp > 0
        ? Number((sumTemp / countTemp).toFixed(1))
        : (typeof sessionSummary?.avgTemperature === 'number' ? Number(sessionSummary.avgTemperature.toFixed(1)) : startTempNum);

    const totalCalories = sessionSummary?.totalCalories ?? (recCalSum > 0 ? Math.round(recCalSum) : null);
    const avgHeartRate = sessionSummary?.avgHeartRate ?? (hrCount > 0 ? Math.round(hrSum / hrCount) : null);
    const maxHeartRate = sessionSummary?.maxHeartRate ?? hrMaxCalc;

    return {
        coords,
        altitudes,
        trackpoints,
        routeName: '',
        distance,
        elevation,
        movingSeconds,
        totalSeconds,
        avgSpeed,
        maxSpeed,
        maxGrade: calculateMaxGrade(coords, altitudes),
        startTime,
        startTemperature: startTempNum,
        avgTemperature: avgTempNum,
        minTemperature: typeof minTemp === 'number' ? Number(minTemp.toFixed(1)) : startTempNum,
        maxTemperature: typeof maxTemp === 'number' ? Number(maxTemp.toFixed(1)) : startTempNum,
        totalCalories,
        avgHeartRate,
        maxHeartRate,
        temperature: startTempNum !== null ? startTempNum : '--'
    };
}

function escapeXml(str) {
    return String(str ?? '')
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&apos;');
}

function slugifyFilename(name) {
    return (String(name || 'ruta')
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .replace(/[^a-zA-Z0-9_-]+/g, '_')
        .replace(/^_+|_+$/g, '') || 'ruta');
}

function triggerBlobDownload(blob, filename) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1500);
}

function fitCrc16(bytes, start = 0, end = bytes.length, crc = 0) {
    const crcTable = [
        0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
        0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400
    ];
    for (let i = start; i < end; i++) {
        const byte = bytes[i];
        let tmp = crcTable[crc & 0x0F];
        crc = (crc >> 4) & 0x0FFF;
        crc = crc ^ tmp ^ crcTable[byte & 0x0F];
        tmp = crcTable[crc & 0x0F];
        crc = (crc >> 4) & 0x0FFF;
        crc = crc ^ tmp ^ crcTable[(byte >> 4) & 0x0F];
    }
    return crc;
}

function buildFitUint8Array(act, points) {
    const FIT_EPOCH_MS = Date.UTC(1989, 11, 31, 0, 0, 0);
    const DEG_TO_SEMICIRCLES = Math.pow(2, 31) / 180;
    const body = [];

    const pushU8 = (v) => body.push(v & 0xFF);
    const pushU16 = (v) => {
        const n = Math.max(0, Math.min(0xFFFF, Math.round(v)));
        body.push(n & 0xFF, (n >> 8) & 0xFF);
    };
    const pushU32 = (v) => {
        const n = Math.max(0, Math.min(0xFFFFFFFF, Math.round(v)));
        body.push(n & 0xFF, (n >> 8) & 0xFF, (n >> 16) & 0xFF, (n >> 24) & 0xFF);
    };
    const pushS32 = (v) => {
        const buf = new ArrayBuffer(4);
        new DataView(buf).setInt32(0, Math.round(v), true);
        const u8 = new Uint8Array(buf);
        body.push(u8[0], u8[1], u8[2], u8[3]);
    };

    const firstTimeMs = (points[0]?.time instanceof Date && !isNaN(points[0].time.getTime()))
        ? points[0].time.getTime()
        : (act.rawStartTime && !isNaN(Date.parse(act.rawStartTime)) ? Date.parse(act.rawStartTime) : Date.now());
    const startFitSec = Math.max(0, Math.floor((firstTimeMs - FIT_EPOCH_MS) / 1000));

    pushU8(0x40); pushU8(0x00); pushU8(0x00);
    pushU16(0);
    pushU8(3);
    pushU8(0); pushU8(1); pushU8(0x00);
    pushU8(1); pushU8(2); pushU8(0x84);
    pushU8(4); pushU8(4); pushU8(0x86);

    pushU8(0x00);
    pushU8(4);
    pushU16(255);
    pushU32(startFitSec);

    pushU8(0x41); pushU8(0x00); pushU8(0x00);
    pushU16(20);
    pushU8(6);
    pushU8(253); pushU8(4); pushU8(0x86);
    pushU8(0);   pushU8(4); pushU8(0x85);
    pushU8(1);   pushU8(4); pushU8(0x85);
    pushU8(2);   pushU8(2); pushU8(0x84);
    pushU8(5);   pushU8(4); pushU8(0x86);
    pushU8(6);   pushU8(2); pushU8(0x84);

    let accDistM = 0;
    let prevPt = null;
    let prevMs = null;

    for (const pt of points) {
        const ptMs = (pt.time instanceof Date && !isNaN(pt.time.getTime())) ? pt.time.getTime() : firstTimeMs;
        const tsSec = Math.max(0, Math.floor((ptMs - FIT_EPOCH_MS) / 1000));

        if (pt.distM !== null && Number.isFinite(pt.distM)) {
            accDistM = Math.max(0, pt.distM);
        } else if (prevPt) {
            accDistM += haversineDistance(prevPt.lat, prevPt.lng, pt.lat, pt.lng) * 1000;
        }

        let speedMs = 0;
        if (pt.speedMs !== null && Number.isFinite(pt.speedMs) && pt.speedMs >= 0) {
            speedMs = pt.speedMs > 30 ? pt.speedMs / 3.6 : pt.speedMs;
        } else if (prevPt && prevMs !== null && ptMs > prevMs) {
            const dM = haversineDistance(prevPt.lat, prevPt.lng, pt.lat, pt.lng) * 1000;
            speedMs = dM / ((ptMs - prevMs) / 1000);
        }

        const altRaw = (pt.ele !== null && Number.isFinite(pt.ele))
            ? Math.max(0, Math.min(65534, Math.round((pt.ele + 500) * 5)))
            : 0xFFFF;

        pushU8(0x01);
        pushU32(tsSec);
        pushS32(Math.round(pt.lat * DEG_TO_SEMICIRCLES));
        pushS32(Math.round(pt.lng * DEG_TO_SEMICIRCLES));
        pushU16(altRaw);
        pushU32(Math.round(accDistM * 100));
        pushU16(Math.max(0, Math.min(65534, Math.round(speedMs * 1000))));

        prevPt = pt;
        prevMs = ptMs;
    }

    pushU8(0x42); pushU8(0x00); pushU8(0x00);
    pushU16(18);
    pushU8(8);
    pushU8(253); pushU8(4); pushU8(0x86);
    pushU8(2);   pushU8(4); pushU8(0x86);
    pushU8(7);   pushU8(4); pushU8(0x86);
    pushU8(8);   pushU8(4); pushU8(0x86);
    pushU8(9);   pushU8(4); pushU8(0x86);
    pushU8(14);  pushU8(2); pushU8(0x84);
    pushU8(15);  pushU8(2); pushU8(0x84);
    pushU8(22);  pushU8(2); pushU8(0x84);

    const lastTimeMs = (points[points.length - 1]?.time instanceof Date && !isNaN(points[points.length - 1].time.getTime()))
        ? points[points.length - 1].time.getTime()
        : firstTimeMs;
    const endFitSec = Math.max(startFitSec, Math.floor((lastTimeMs - FIT_EPOCH_MS) / 1000));
    const distKm = Number(act.distance || (accDistM / 1000) || 0);
    const movingSec = Number(act.moving_seconds || 0);
    const totalSec = Number(act.total_seconds || movingSec || 0);
    const avgSpdMs = Number(act.avg_speed || 0) / 3.6;
    const maxSpdMs = Number(act.max_speed || 0) / 3.6;
    const ascentM = Number(act.elevation || 0);

    pushU8(0x02);
    pushU32(endFitSec);
    pushU32(startFitSec);
    pushU32(totalSec * 1000);
    pushU32(movingSec * 1000);
    pushU32(distKm * 100000);
    pushU16(avgSpdMs * 1000);
    pushU16(maxSpdMs * 1000);
    pushU16(ascentM);

    const dataBytes = Uint8Array.from(body);
    const header = new Uint8Array(14);
    const hView = new DataView(header.buffer);
    header[0] = 14;
    header[1] = 0x20;
    hView.setUint16(2, 2100, true);
    hView.setUint32(4, dataBytes.length, true);
    header[8] = 46; header[9] = 70; header[10] = 73; header[11] = 84;
    const headerCrc = fitCrc16(header, 0, 12, 0);
    hView.setUint16(12, headerCrc, true);

    const full = new Uint8Array(14 + dataBytes.length + 2);
    full.set(header, 0);
    full.set(dataBytes, 14);
    const fileCrc = fitCrc16(full, 0, 14 + dataBytes.length, 0);
    new DataView(full.buffer).setUint16(14 + dataBytes.length, fileCrc, true);
    return full;
}