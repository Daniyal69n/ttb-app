import argparse
import gzip
import json
import math
import re
from pathlib import Path

import osmium


CITY_PLACES = {"city"}
AREA_PLACES = {
    "suburb",
    "neighbourhood",
    "quarter",
    "locality",
    "district",
    "borough",
    "town",
    "municipality",
    "village",
    "hamlet",
}
POI_KEYS = {
    "amenity",
    "shop",
    "tourism",
    "leisure",
    "office",
    "historic",
    "craft",
    "healthcare",
    "sport",
}
BUILDING_POIS = {
    "commercial",
    "hospital",
    "hotel",
    "mall",
    "school",
    "supermarket",
    "university",
}


def _first(tags, keys):
    for key in keys:
        value = tags.get(key)
        if value:
            return value
    return None


def _classify(tags):
    place_type = tags.get("place")
    if place_type in CITY_PLACES:
        return "city"
    if place_type in AREA_PLACES:
        return "area"
    if tags.get("boundary") == "administrative" and tags.get("admin_level") in {
        "8",
        "9",
        "10",
        "11",
    }:
        return "area"
    if any(tags.get(key) for key in POI_KEYS):
        return "poi"
    if tags.get("building") in BUILDING_POIS:
        return "poi"
    if tags.get("landuse") in {"commercial", "industrial", "residential", "retail"}:
        return "area"
    if tags.get("railway") in {"station", "halt", "tram_stop"}:
        return "poi"
    return None


def _record(tags, latitude, longitude):
    kind = _classify(tags)
    name = _first(tags, ("name:en", "name", "name:ur", "official_name"))
    if kind is None or not name:
        return None

    record = {
        "kind": kind,
        "name": name,
        "lat": round(latitude, 6),
        "lon": round(longitude, 6),
    }
    area = _first(
        tags,
        (
            "addr:suburb",
            "addr:neighbourhood",
            "addr:quarter",
            "addr:district",
            "addr:city_district",
            "suburb",
            "neighbourhood",
        ),
    )
    city = _first(tags, ("addr:city:en", "addr:city", "is_in:city"))
    if area:
        record["area"] = area
    if city:
        record["city"] = city
    return record


class PoiHandler(osmium.SimpleHandler):
    def __init__(self):
        super().__init__()
        self.records = []
        self.seen = set()

    def _add(self, tags, latitude, longitude):
        record = _record(tags, latitude, longitude)
        if record is None:
            return
        key = (
            record["kind"],
            record["name"].casefold(),
            record["lat"],
            record["lon"],
        )
        if key not in self.seen:
            self.seen.add(key)
            self.records.append(record)

    def node(self, node):
        if not node.location.valid():
            return
        self._add(node.tags, node.location.lat, node.location.lon)

    def way(self, way):
        if _classify(way.tags) is None:
            return
        if not _first(way.tags, ("name:en", "name", "name:ur", "official_name")):
            return

        coordinates = []
        for node in way.nodes:
            try:
                coordinates.append((node.lat, node.lon))
            except RuntimeError:
                continue
        if len(coordinates) > 1 and coordinates[0] == coordinates[-1]:
            coordinates.pop()
        if not coordinates:
            return
        latitude = sum(point[0] for point in coordinates) / len(coordinates)
        longitude = sum(point[1] for point in coordinates) / len(coordinates)
        self._add(way.tags, latitude, longitude)

    def normalize_city_labels(self):
        known_cities = sorted(
            {
                record["name"]
                for record in self.records
                if record["kind"] == "city"
            },
            key=len,
            reverse=True,
        )
        for record in self.records:
            city = record.get("city")
            if city is None:
                continue

            known_city = next(
                (
                    candidate
                    for candidate in known_cities
                    if re.search(
                        rf"(?<!\w){re.escape(candidate)}(?!\w)",
                        city,
                        re.IGNORECASE,
                    )
                ),
                None,
            )
            if known_city is not None:
                record["city"] = known_city
                prefix = city[: city.casefold().find(known_city.casefold())].strip(
                    " ,("
                )
                if prefix:
                    record.setdefault("area", prefix)
                continue

            record.pop("city", None)
            if not record.get("area"):
                record["area"] = city

    def inherit_nearby_poi_labels(self):
        cell_size = 0.002
        sources = [
            record
            for record in self.records
            if record["kind"] == "poi" and (record.get("area") or record.get("city"))
        ]
        grid = {}
        for record in sources:
            cell = self._cell(record, cell_size)
            grid.setdefault(cell, []).append(record)

        for record in self.records:
            if record["kind"] != "poi" or (
                record.get("area") and record.get("city")
            ):
                continue
            tokens = self._name_tokens(record["name"])
            related = []
            for lat_cell in range(
                math.floor(record["lat"] / cell_size) - 1,
                math.floor(record["lat"] / cell_size) + 2,
            ):
                for lon_cell in range(
                    math.floor(record["lon"] / cell_size) - 1,
                    math.floor(record["lon"] / cell_size) + 2,
                ):
                    related.extend(grid.get((lat_cell, lon_cell), ()))

            best_source = None
            best_distance = 100.0
            for candidate in related:
                candidate_tokens = self._name_tokens(candidate["name"])
                same_name = record["name"].casefold() == candidate["name"].casefold()
                shared_tokens = tokens & candidate_tokens
                if not same_name and not (
                    len(shared_tokens) >= 2
                    and (
                        tokens <= candidate_tokens
                        or candidate_tokens <= tokens
                    )
                ):
                    continue
                distance = self._distance_meters(record, candidate)
                if distance < best_distance:
                    best_source = candidate
                    best_distance = distance

            if best_source is not None:
                for key in ("area", "city"):
                    if not record.get(key) and best_source.get(key):
                        record[key] = best_source[key]

    @staticmethod
    def _cell(record, size):
        return (
            math.floor(record["lat"] / size),
            math.floor(record["lon"] / size),
        )

    @staticmethod
    def _name_tokens(name):
        return set(re.findall(r"\w+", name.casefold())) - {"a", "an", "the"}

    @staticmethod
    def _distance_meters(first, second):
        latitude1 = math.radians(first["lat"])
        latitude2 = math.radians(second["lat"])
        latitude_delta = latitude2 - latitude1
        longitude_delta = math.radians(second["lon"] - first["lon"])
        haversine = (
            math.sin(latitude_delta / 2) ** 2
            + math.cos(latitude1)
            * math.cos(latitude2)
            * math.sin(longitude_delta / 2) ** 2
        )
        return 6371000 * 2 * math.asin(math.sqrt(haversine))


def main():
    parser = argparse.ArgumentParser(
        description="Extract named Pakistan POIs and localities from an OSM PBF."
    )
    parser.add_argument("input_pbf", type=Path)
    parser.add_argument("output_gzip_json", type=Path)
    args = parser.parse_args()

    handler = PoiHandler()
    handler.apply_file(str(args.input_pbf), locations=True)
    handler.normalize_city_labels()
    handler.inherit_nearby_poi_labels()
    handler.records.sort(key=lambda item: (item["kind"], item["name"].casefold()))

    args.output_gzip_json.parent.mkdir(parents=True, exist_ok=True)
    with args.output_gzip_json.open("wb") as raw_file:
        with gzip.GzipFile(fileobj=raw_file, mode="wb", compresslevel=9, mtime=0) as out:
            out.write(
                json.dumps(
                    handler.records,
                    ensure_ascii=False,
                    separators=(",", ":"),
                ).encode("utf-8")
            )

    print(f"Records: {len(handler.records)}")
    print(f"Compressed bytes: {args.output_gzip_json.stat().st_size}")


if __name__ == "__main__":
    main()
