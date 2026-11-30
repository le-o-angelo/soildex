from typing import Optional
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
import joblib
import pandas as pd
from pydantic import BaseModel

app = FastAPI(title="Soil Quality Rating API")

@app.get("/")
def health_check():
    return {"status": "ok", "service": "SoilDex API"}

# Allow your Flutter Web/Mobile app to connect without browser security blocks
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# Load the saved brain once when the server starts
bundle = joblib.load("soil_rating_model.joblib")
model = bundle["model"]
feature_columns = bundle["feature_columns"]

# Map specific user-selected crops to your dataset's 3 categories
CROP_TO_CATEGORY = {
    # Cereals
    "rice": "cereal",
    "palay": "cereal",
    "maize": "cereal",
    "corn": "cereal",
    "mais": "cereal",
    "wheat": "cereal",
    "sorghum": "cereal",
    "batad": "cereal",  # Native sorghum
    "adlai": "cereal",  # Job's tears (heirloom grain)
    # Legumes
    "soybean": "legume",
    "chickpea": "legume",
    "lentil": "legume",
    "beans": "legume",
    "mung bean": "legume",
    "munggo": "legume",
    "string beans": "legume",
    "sitaw": "legume",
    "winged bean": "legume",
    "sigarilyas": "legume",
    "hyacinth bean": "legume",
    "bataw": "legume",
    "lima bean": "legume",
    "patani": "legume",
    "pigeon pea": "legume",
    "kadyos": "legume",
    "peanut": "legume",
    "mani": "legume",
    # Vegetables (including traditional root crops and gourds)
    "tomato": "vegetable",
    "kamatis": "vegetable",
    "lettuce": "vegetable",
    "potato": "vegetable",
    "patatas": "vegetable",
    "carrot": "vegetable",
    "eggplant": "vegetable",
    "talong": "vegetable",
    "bitter gourd": "vegetable",
    "ampalaya": "vegetable",
    "squash": "vegetable",
    "kalabasa": "vegetable",
    "bottle gourd": "vegetable",
    "upo": "vegetable",
    "sponge gourd": "vegetable",
    "patola": "vegetable",
    "okra": "vegetable",
    "water spinach": "vegetable",
    "kangkong": "vegetable",
    "bok choy": "vegetable",
    "pechay": "vegetable",
    "malunggay": "vegetable",
    "moringa": "vegetable",
    "taro": "vegetable",
    "gabi": "vegetable",
    "sweet potato": "vegetable",
    "kamote": "vegetable",
    "cassava": "vegetable",
    "kamoteng kahoy": "vegetable",
    "purple yam": "vegetable",
    "ube": "vegetable",
    # Direct category pass-throughs
    "cereal": "cereal",
    "legume": "legume",
    "vegetable": "vegetable",
}


# Define the exact JSON data Flutter will send
class SoilInput(BaseModel):
    ph: float
    moisture: float
    ec: float
    temperature: float
    plant: Optional[str] = None  # Optional! Leave empty/null for general rating


def predict_for_category(data: SoilInput, category: str) -> float:
    row = pd.DataFrame([{
        "soil_ph": data.ph,
        "soil_moisture_pct": data.moisture,
        "salinity_ec": data.ec,
        "soil_temp_c": data.temperature,
        "plant_category_cereal": 1 if category == "cereal" else 0,
        "plant_category_legume": 1 if category == "legume" else 0,
        "plant_category_vegetable": 1 if category == "vegetable" else 0,
    }])[feature_columns]
    score = float(model.predict(row)[0])
    return round(score * 100, 1)  # Convert 0.0-1.0 to 0-100%

def score_to_grade(score: float) -> str:
    if score >= 85:
        return "A"
    elif score >= 70:
        return "B"
    elif score >= 50:
        return "C"
    else:
        return "D"


def build_remediation_tip(data: SoilInput) -> str:
    tips = []

    if data.ph < 5.5:
        tips.append("Soil is acidic; consider agricultural lime and re-test pH.")
    elif data.ph > 7.5:
        tips.append("Soil is alkaline; organic matter or compost can help buffer pH.")

    if data.moisture < 30:
        tips.append("Moisture is low; consider irrigation or mulching to retain water.")
    elif data.moisture > 80:
        tips.append("Moisture is very high; check drainage to avoid waterlogging.")

    if data.ec > 2.0:
        tips.append("Salinity (EC) is elevated; leaching with clean water may help.")

    if data.temperature > 35:
        tips.append("Soil temperature is high; surface mulch can help cool the root zone.")
    elif data.temperature < 15:
        tips.append("Soil temperature is cool; germination or growth may slow down.")

    if not tips:
        return "Sensor readings look balanced within general ranges; maintain regular monitoring."

    return " ".join(tips)


@app.post("/rate-soil")
def rate_soil(data: SoilInput):
    # MODE 1: User selected a specific plant
    if data.plant and data.plant.strip():
        clean_plant = data.plant.strip().lower()
        category = CROP_TO_CATEGORY.get(clean_plant)

        if not category:
            return {
                "error": (
                    f"Unknown plant '{data.plant}'. Supported:"
                    f" {list(CROP_TO_CATEGORY.keys())}"
                )
            }

        score = predict_for_category(data, category)

        tip = build_remediation_tip(data)

        # Inside MODE 1 return dict:
        return {
            "mode": "plant_specific",
            "plant": data.plant,
            "category_used": category,
            "rating_percent": score,
            "grade": score_to_grade(score),
            "status": (
                "Optimal"
                if score >= 75
                else ("Moderate" if score >= 50 else "Poor")
            ),
            "remediation_tip": tip,
        }

    # MODE 2: General soil quality (no plant chosen)
    scores = {
        cat: predict_for_category(data, cat)
        for cat in ["cereal", "legume", "vegetable"]
    }
    avg_score = round(sum(scores.values()) / len(scores), 1)
    best_category = max(scores, key=scores.get)

    return {
            "mode": "general",
            "rating_percent": avg_score,
            "grade": score_to_grade(avg_score),
            "best_suited_for": best_category,
            "breakdown": scores,
            "status": (
                "Optimal"
                if avg_score >= 75
                else ("Moderate" if avg_score >= 50 else "Poor")
            ),
            "remediation_tip": tip,
        }