// Task: json - parse a JSON document, aggregate it, and write a filtered, sorted subset back as JSON.
//
// Third-party variant: nlohmann/json 3.12.0 (MIT, header-only; last release over a year ago).
// nlohmann::json::parse reads the whole file into its DOM: objects are std::maps, arrays
// std::vectors, strings std::strings with escapes and \uXXXX surrogate pairs decoded to UTF-8,
// numbers kept as int64 / uint64 / double as written. The aggregation keeps std::string_view keys
// into that tree (get_ref), as the standard-library version does with its own tree.
//
// The output array is built as nlohmann::ordered_json objects (keys in the spec's order) and
// written with dump(): ids and scores keep the number kind they were parsed as, and strings come
// out with nlohmann's escaping (the harness compares the file semantically). note_codepoints
// counts UTF-8 lead bytes, i.e. every byte that is not 10xxxxxx.
#include <algorithm>
#include <cstdint>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include <nlohmann/json.hpp>

using nlohmann::json;

struct Pick {
    double id, score;
    const json *id_value, *name, *city, *score_value;
};

static const json* member(const json& obj, const char* key)
{
    if (!obj.is_object()) return nullptr;
    auto it = obj.find(key);
    return it == obj.end() ? nullptr : &*it;
}

int main(int argc, char** argv)
{
    if (argc < 3) {
        std::cerr << "usage: json input.json output.json\n";
        return 1;
    }
    std::ifstream file(argv[1], std::ios::binary);
    if (!file) {
        std::cerr << "cannot open " << argv[1] << '\n';
        return 1;
    }

    json doc;
    try {
        doc = json::parse(file);
    } catch (const std::exception& e) {
        std::cerr << "json: " << e.what() << '\n';
        return 1;
    }
    const json* records = member(doc, "records");
    if (!records || !records->is_array()) {
        std::cerr << "json: no records array\n";
        return 1;
    }

    std::int64_t active = 0, note_cp = 0;
    double score_sum = 0;
    std::unordered_set<std::string_view> tags;
    std::unordered_map<std::string_view, std::int64_t> cities;
    std::vector<Pick> picks;

    for (const json& r : *records) {
        const json* address = member(r, "address");
        const json* city = address ? member(*address, "city") : nullptr;
        const json* score = member(r, "score");
        const json* tag_list = member(r, "tags");
        if (!city || !city->is_string() || !score || !score->is_number() || !tag_list || !tag_list->is_array()) {
            std::cerr << "json: unexpected record layout\n";
            return 1;
        }
        const json* active_value = member(r, "active");
        const bool is_active = active_value && active_value->is_boolean() && active_value->get<bool>();
        const double s = score->get<double>();

        active += is_active;
        score_sum += s;
        for (const json& t : *tag_list)
            if (t.is_string()) tags.insert(t.get_ref<const std::string&>());
        if (const json* notes = member(r, "notes"); notes && notes->is_string()) {
            const std::string& n = notes->get_ref<const std::string&>();
            note_cp += std::count_if(n.begin(), n.end(), [](char c) { return (static_cast<unsigned char>(c) & 0xC0) != 0x80; });
        }
        const std::string& city_name = city->get_ref<const std::string&>();
        ++cities[city_name];

        if (is_active && s >= 90) {
            const json* id = member(r, "id");
            const json* name = member(r, "name");
            if (!id || !id->is_number() || !name || !name->is_string()) {
                std::cerr << "json: unexpected record layout\n";
                return 1;
            }
            picks.push_back({id->get<double>(), s, id, name, city, score});
        }
    }

    std::sort(picks.begin(), picks.end(), [](const Pick& a, const Pick& b) {
        return a.score != b.score ? a.score > b.score : a.id < b.id;
    });
    nlohmann::ordered_json out_doc = nlohmann::ordered_json::array();
    for (const Pick& p : picks) {
        nlohmann::ordered_json o;
        o["id"] = *p.id_value;
        o["name"] = *p.name;
        o["city"] = *p.city;
        o["score"] = *p.score_value;
        out_doc.push_back(std::move(o));
    }
    std::ofstream out(argv[2], std::ios::binary | std::ios::trunc);
    out << out_doc.dump() << '\n';
    out.close();
    if (!out) {
        std::cerr << "json: cannot write " << argv[2] << '\n';
        return 1;
    }

    std::vector<std::pair<std::string_view, std::int64_t>> top(cities.begin(), cities.end());
    std::sort(top.begin(), top.end(), [](const auto& a, const auto& b) {
        return a.second != b.second ? a.second > b.second : a.first < b.first;   // byte order = code point order
    });

    std::cout << "records=" << records->size() << '\n'
              << "active=" << active << '\n'
              << "score_sum=" << std::fixed << std::setprecision(2) << score_sum << '\n'
              << "unique_tags=" << tags.size() << '\n'
              << "note_codepoints=" << note_cp << '\n';
    for (std::size_t k = 0; k < top.size() && k < 5; ++k)
        std::cout << "city=" << top[k].first << ' ' << top[k].second << '\n';
}
